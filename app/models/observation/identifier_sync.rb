# frozen_string_literal: true

# Keeps an Observation's identified Participant in step with its ID By
# note: a textile User link means that User's Participant, text
# matching a Participant's spelling, name or iNat handle means that
# Participant, and other text stays text with no link, unless it came
# from the Observation form, which creates a Participant for one new
# name.
class Observation::IdentifierSync
  def initialize(observation)
    @observation = observation
  end

  def sync!
    wanted = participant_for(Observation.id_by_note(@observation.notes))
    kept = identified_links.select { |link| link.participant_id == wanted&.id }
    (identified_links - kept).each(&:destroy!)
    return if wanted.nil? || kept.any?

    ObservationParticipant.create!(observation: @observation,
                                   participant: wanted,
                                   role: :identified, source: :entered)
  end

  private

  def identified_links
    @identified_links ||= ObservationParticipant.identified.
                          where(observation_id: @observation.id).to_a
  end

  def participant_for(text)
    text = text.to_s.strip
    return if text.blank?

    user = linked_user(text)
    return Participant.for_user(user) if user

    Participant.matching(text) || new_participant(text)
  end

  def linked_user(text)
    ref = text[Observation::COLLECTOR_USER_MARKUP, 1]
    Observation.user_by_login_or_name(ref.strip) if ref
  end

  def new_participant(text)
    return unless @observation.form_creates_participants

    Participant.create_for_name(text)
  end
end
