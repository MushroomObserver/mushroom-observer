# frozen_string_literal: true

class Tab::Participant::HiddenIndex < Tab::Base
  def title = :participant_index_hidden.t
  def path = participants_path(hidden: true)
  def alt_title = "hidden_participants_index"
end
