# frozen_string_literal: true

class Tab::Project::Analytics < Tab::Base
  def initialize(project:)
    super()
    @project = project
  end

  def title = :project_analytics.l

  def path = project_analytics_path(project_id: @project.id)

  def alt_title = "analytics"
end
