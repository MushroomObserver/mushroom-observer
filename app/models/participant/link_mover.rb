# frozen_string_literal: true

# Moves spellings and Observation links from one Participant to
# another and records what moved, for merge, split and undo. The moves
# themselves skip the per-link log entries: the event on each
# Participant lists them instead, which is what undo reads back.
class Participant::LinkMover
  attr_reader :moved_links, :dropped_links, :moved_spellings

  def initialize(from:, to:)
    @from = from
    @to = to
    @moved_links = []
    @dropped_links = []
    @moved_spellings = []
    @observation_ids = Set.new
  end

  def move_links(links)
    PaperTrail.request(enabled: false) do
      links.each { |link| move_link(link) }
    end
  end

  def move_spellings(spellings)
    PaperTrail.request(enabled: false) do
      spellings.each { |spelling| move_spelling(spelling) }
    end
  end

  # Marks an Observation whose links changed outside the mover.
  def touch(observation_id)
    @observation_ids << observation_id
  end

  # Brings each touched Observation's collector text in line with its
  # links.
  def rebuild_collectors!
    Observation.where(id: @observation_ids.to_a).find_each do |obs|
      Observation::ParticipantSync.new(obs).rebuild_collector!
    end
  end

  def record
    { "from" => @from.id, "to" => @to.id, "links" => @moved_links,
      "dropped" => @dropped_links, "spellings" => @moved_spellings }
  end

  private

  # Where the destination already has this Observation in this role, the
  # stronger source stays on its link and this one goes.
  def move_link(link)
    @observation_ids << link.observation_id
    existing = ObservationParticipant.find_by(
      observation_id: link.observation_id, participant_id: @to.id,
      role: link.role
    )
    return drop_link(link, existing) if existing

    link.update!(participant_id: @to.id)
    @moved_links << link.id
  end

  def drop_link(link, existing)
    existing.update!(source: link.source) if link.stronger_than?(existing)
    @dropped_links << { "observation_id" => link.observation_id,
                        "role" => link.role, "source" => link.source }
    link.destroy!
  end

  def move_spelling(spelling)
    if @to.spellings.any? { |s| s.spelling.casecmp?(spelling.spelling) }
      spelling.destroy!
    else
      spelling.update!(participant_id: @to.id)
      @moved_spellings << spelling.id
    end
  end
end
