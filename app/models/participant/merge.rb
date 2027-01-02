# frozen_string_literal: true

# Merges one Participant into another: the same individual entered
# twice. Every spelling and Observation link moves to the survivor,
# along with the account and iNat handle when the survivor has none,
# and the merged Participant stays, hidden, as a redirect to it. Both
# log the event with what moved, so Participant::Unmerge can put it
# back.
class Participant::Merge
  class Refused < StandardError; end

  def initialize(merged:, survivor:, note:)
    @merged = merged
    @survivor = survivor.current
    @note = note
  end

  def merge!
    refuse_if_invalid
    mover = Participant::LinkMover.new(from: @merged, to: @survivor)
    Participant.transaction do
      mover.move_links(@merged.observation_participants.to_a)
      mover.move_spellings(@merged.spellings.to_a)
      moved = mover.record.merge(identity_moves)
      redirect_merged(moved)
      @survivor.save_event!("merge", note: @note, moved:)
      mover.rebuild_collectors!
    end
    @survivor
  end

  private

  def refuse_if_invalid
    raise(Refused.new(:participant_merge_same.l)) if @merged == @survivor
    raise(Refused.new(:participant_merge_already.l)) if @merged.merged_into
    return unless @merged.user_id

    raise(Refused.new(:participant_merge_two_accounts.l)) if @survivor.user_id
    return unless @survivor.inat_username

    raise(Refused.new(:participant_merge_into_account.l))
  end

  # The account and handle move only to a survivor without one.
  def identity_moves
    moves = {}
    moves["user_id"] = @merged.user_id if @merged.user_id && !@survivor.user_id
    if @merged.inat_username && !@survivor.inat_handle
      moves["inat_username"] = @merged.inat_username
    end
    moves
  end

  def redirect_merged(moved)
    @merged.update_columns(user_id: nil, inat_username: nil)
    @merged.assign_attributes(hidden: true, merged_into: @survivor)
    @merged.save_event!("merge", note: @note, moved:)
    @survivor.user_id = moved["user_id"] if moved["user_id"]
    return unless moved["inat_username"]

    @survivor.inat_username = moved["inat_username"]
  end
end
