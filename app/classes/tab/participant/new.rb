# frozen_string_literal: true

class Tab::Participant::New < Tab::Base
  def title = :create_participant.t
  def path = new_participant_path
  def alt_title = "new_participant"
end
