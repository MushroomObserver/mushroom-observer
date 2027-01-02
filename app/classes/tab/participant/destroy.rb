# frozen_string_literal: true

class Tab::Participant::Destroy < Tab::Base
  def initialize(participant:)
    super()
    @participant = participant
  end

  def title = :destroy_participant.t
  def path = participant_path(@participant.id)
  def alt_title = "destroy_participant"
  def html_options = { button: :destroy }
end
