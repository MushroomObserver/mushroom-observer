# frozen_string_literal: true

class Tab::Participant::Edit < Tab::Base
  def initialize(participant:)
    super()
    @participant = participant
  end

  def title = :edit_participant.t
  def path = edit_participant_path(@participant.id)
  def alt_title = "edit_participant"
end
