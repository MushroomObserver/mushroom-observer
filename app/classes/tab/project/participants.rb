# frozen_string_literal: true

class Tab::Project::Participants < Tab::Base
  def initialize(project:)
    super()
    @project = project
  end

  def title = :participants.ti
  def path = project_participants_path(project_id: @project.id)
  def alt_title = "participants"
end
