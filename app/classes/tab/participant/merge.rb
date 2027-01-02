# frozen_string_literal: true

class Tab::Participant::Merge < Tab::Base
  def initialize(participant:)
    super()
    @participant = participant
  end

  def title = :participant_merge.t
  def path = new_participant_merge_path(@participant.id)
  def alt_title = "participant_merge"
end
