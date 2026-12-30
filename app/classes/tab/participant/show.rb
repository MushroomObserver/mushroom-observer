# frozen_string_literal: true

class Tab::Participant::Show < Tab::Base
  def initialize(participant:)
    super()
    @participant = participant
  end

  def title = :participant_back_to.t(name: @participant.name)
  def path = participant_path(@participant.id)
  def alt_title = "participant"
end
