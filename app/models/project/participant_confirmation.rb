# frozen_string_literal: true

# What a Project admin confirms on the Participants tab. Attaching
# strings to a Participant records them as its spellings and points the
# Project's Observations showing them at it, which rewrites their
# collector text to the standard form. Splitting a string that names
# several people points those Observations at each of them.
class Project::ParticipantConfirmation
  attr_reader :changed, :skipped

  def initialize(project)
    @project = project
    @changed = 0
    @skipped = []
  end

  # "p12" is Participant 12; "u3" is User 3's Participant, created if
  # needed.
  def self.candidate(key)
    case key.to_s
    when /\Ap(\d+)\z/ then Participant.safe_find(Regexp.last_match(1))&.current
    when /\Au(\d+)\z/
      user = User.safe_find(Regexp.last_match(1))
      user && Participant.for_user(user)
    end
  end

  def self.named(name)
    name = name.to_s.squish
    return if name.blank?

    Participant.matching(name) || Participant.create!(name:)
  end

  def attach!(texts, participant)
    Participant.transaction do
      texts.each { |text| record_spelling(text, participant) }
      assign(texts, [participant])
    end
  end

  def split!(text, participants)
    Participant.transaction { assign([text], participants) }
  end

  # How many of the Project's Observations confirming these strings
  # would change.
  def preview(texts)
    unresolved(texts).count
  end

  private

  # A spelling another Participant holds stays with it.
  def record_spelling(text, participant)
    return if text.casecmp?(participant.name)

    owner = ParticipantSpelling.where(spelling: text).first&.participant
    return @skipped << text if owner && owner != participant

    participant.add_spelling(text)
  end

  def assign(texts, participants)
    unresolved(texts).find_each do |obs|
      Observation::ParticipantSync.new(obs).assign!(participants)
      @changed += 1
    end
  end

  def unresolved(texts)
    @project.observations.where(collector: texts).
      where.not(id: ObservationParticipant.collected.select(:observation_id))
  end
end
