# frozen_string_literal: true

class Tab::Participant::Index < Tab::Base
  def title = :participant_index.t
  def path = participants_path
  def alt_title = "participants_index"
end
