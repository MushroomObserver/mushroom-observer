# frozen_string_literal: true

# Hide, or unhide, a Participant (the form asks for a note).
class Tab::Participant::Visibility < Tab::Base
  def initialize(participant:)
    super()
    @participant = participant
  end

  def title
    @participant.hidden ? :unhide_participant.t : :hide_participant.t
  end

  def path = edit_participant_visibility_path(@participant.id)
  def alt_title = "participant_visibility"
end
