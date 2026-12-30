# frozen_string_literal: true

# Keeps an Observation's collected Participants and its collector text
# in step, in both directions:
#
# * When the collector text or linked User changes on save, the
#   collected links follow: a linked User means that User's
#   Participant, a text matching a Participant's spelling, name or iNat
#   handle means that Participant, and any other text stays text with
#   no link until someone confirms who it is, unless it came from the
#   Observation form, which creates a Participant for one new name.
# * When the links are set directly (`assign!`), the collector text and
#   linked User are rebuilt from them.
class Observation::ParticipantSync
  JOINER = ", "

  def initialize(observation)
    @observation = observation
  end

  def from_collector(source)
    replace_links(participants_for_collector, source)
  end

  def assign!(participants, source: :entered)
    participants = participants.compact.map(&:current).uniq
    Observation.transaction do
      replace_links(participants, source)
      @observation.syncing_participants = true
      @observation.update!(collector_attributes(participants))
    ensure
      @observation.syncing_participants = false
    end
  end

  # Rebuilds the collector text and linked User from the collected links
  # as they stand, after links were moved between Participants.
  def rebuild_collector!
    participants = collected_links.map(&:participant)
    @observation.syncing_participants = true
    @observation.update!(collector_attributes(participants))
  ensure
    @observation.syncing_participants = false
  end

  private

  def participants_for_collector
    chosen = @observation.chosen_collector_participant
    return [chosen] if chosen
    if @observation.collector_user
      return [Participant.for_user(@observation.collector_user)]
    end

    [Participant.matching(@observation.collector) ||
      new_participant].compact
  end

  # Only for the Observation form, and only for text naming one person:
  # text naming several stays text for a Project admin to split.
  def new_participant
    text = ParticipantSpelling.normalize(@observation.collector)
    return unless @observation.new_collector_participant && text.present?
    return if Project::ParticipantSuggestions::SEVERAL_PEOPLE.match?(text)

    participant = Participant.create!(name: text)
    participant.add_spelling(text)
    participant
  end

  def replace_links(participants, source)
    links = collected_links
    links.reject { |link| participants.include?(link.participant) }.
      each(&:destroy!)
    participants.each do |participant|
      link = links.find { |l| l.participant_id == participant.id }
      link ? update_source(link, source) : add_link(participant, source)
    end
  end

  def update_source(link, source)
    link.update!(source:) if link.source != source.to_s
  end

  def add_link(participant, source)
    @observation.observation_participants.create!(
      participant:, role: :collected, source:
    )
  end

  def collected_links
    ObservationParticipant.collected.includes(:participant).
      where(observation_id: @observation.id).order(:id).to_a
  end

  def collector_attributes(participants)
    user = participants.one? ? participants.first.user : nil
    text = participants.map(&:collector_text).join(JOINER).presence
    { collector: text, collector_user_id: user&.id }
  end
end
