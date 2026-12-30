# frozen_string_literal: true

class Tab::Participant::Split < Tab::Base
  def initialize(participant:)
    super()
    @participant = participant
  end

  def title = :participant_split.t
  def path = new_participant_split_path(@participant.id)
  def alt_title = "participant_split"
end
