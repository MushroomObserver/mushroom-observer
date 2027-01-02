# frozen_string_literal: true

# Undoes the latest merge of a Participant: moves the spellings, links,
# account and handle the merge recorded back from the survivor, and
# unhides it. A link the survivor no longer holds as the merge left it
# (removed, or changed since) is not moved; `conflicts` lists those
# Observations for a person to sort out.
class Participant::Unmerge
  class Refused < StandardError; end

  attr_reader :conflicts

  def initialize(merged:, note:)
    @merged = merged
    @note = note
    @conflicts = []
  end

  def unmerge!
    @survivor = @merged.merged_into
    raise(Refused.new(:participant_unmerge_not_merged.l)) unless @survivor

    @record = merge_record
    Participant.transaction { restore }
    @merged
  end

  private

  def merge_record
    version = ParticipantVersion.
              where(item_type: "Participant", item_id: @merged.id,
                    event: "merge").newest_first.first
    version&.moved_links || raise(Refused.new(:participant_unmerge_no_log.l))
  end

  def restore
    mover = Participant::LinkMover.new(from: @survivor, to: @merged)
    mover.move_links(returnable_links)
    mover.move_spellings(@survivor.spellings.
                         where(id: @record["spellings"]).to_a)
    restore_dropped_links(mover)
    restore_identity
    moved = mover.record.merge("conflicts" => @conflicts)
    @survivor.save_event!("unmerge", note: @note, moved:)
    @merged.save_event!("unmerge", note: @note, moved:)
    mover.rebuild_collectors!
  end

  def returnable_links
    ids = Array(@record["links"])
    links = ObservationParticipant.where(id: ids,
                                         participant_id: @survivor.id).to_a
    @conflicts.concat(missing_observation_ids(ids, links))
    links
  end

  def missing_observation_ids(ids, links)
    gone = ids - links.map(&:id)
    return [] if gone.empty?

    ParticipantVersion.where(item_type: "ObservationParticipant",
                             item_id: gone).
      filter_map { |v| v.changeset.dig("observation_id", 1) }.uniq
  end

  # Links the merge dropped because the survivor already had that
  # Observation in that role. The survivor keeps its link.
  def restore_dropped_links(mover)
    PaperTrail.request(enabled: false) do
      Array(@record["dropped"]).each do |attrs|
        next unless Observation.exists?(attrs["observation_id"])

        ObservationParticipant.find_or_create_by!(
          observation_id: attrs["observation_id"], role: attrs["role"],
          participant_id: @merged.id
        ) { |link| link.source = attrs["source"] }
        mover.touch(attrs["observation_id"])
      end
    end
  end

  def restore_identity
    if @record["user_id"] && @survivor.user_id == @record["user_id"]
      @survivor.update_columns(user_id: nil)
      @merged.user_id = @record["user_id"]
    end
    if @record["inat_username"] &&
       @survivor.inat_username == @record["inat_username"]
      @survivor.update_columns(inat_username: nil)
      @merged.inat_username = @record["inat_username"]
    end
    @merged.assign_attributes(hidden: false, merged_into: nil)
  end
end
