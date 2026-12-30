# frozen_string_literal: true

class Tab::Participant::Unmerge < Tab::Base
  def initialize(participant:)
    super()
    @participant = participant
  end

  def title = :participant_unmerge.t
  def path = new_participant_unmerge_path(@participant.id)
  def alt_title = "participant_unmerge"
end
