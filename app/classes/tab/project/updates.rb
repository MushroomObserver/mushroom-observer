# frozen_string_literal: true

class Tab::Project::Updates < Tab::Base
  def initialize(project:)
    super()
    @project = project
  end

  # Both kinds of row the page lists: what is waiting to be added,
  # and what arrived unattended and has had nobody look at it
  # (#5853).
  def title
    "#{@project.review_queue_observations_count} #{:project_updates_title.l}"
  end

  def path
    project_updates_path(project_id: @project.id)
  end

  def alt_title
    "updates"
  end
end
