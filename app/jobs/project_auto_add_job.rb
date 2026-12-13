# frozen_string_literal: true

# Adds the MO Observations matching a project to it, for the projects
# whose admins asked MO to do that without being asked (#5853). The
# iNaturalist half of the same idea is Inat::ImportPass; this is MO's,
# and it has no import limit to respect, since a project holds as many
# Observations as it holds.
#
# What arrives this way arrives unreviewed: nobody has looked at it,
# which is what the project's review queue is for.
class ProjectAutoAddJob < ApplicationJob
  queue_as :maintenance

  def perform
    Project.adding_automatically.find_each { |project| add_to(project) }
  end

  private

  # The candidates the project's own page lists, which is the same
  # scope Add All works through.
  def add_to(project)
    ids = Observation.project_new_candidates(project).pluck(:id)
    return if ids.empty?

    added = project.bulk_add_observations(ids, unreviewed: true)
    return if added.to_i.zero?

    Rails.logger.info(
      "ProjectAutoAddJob: added #{added} observations to project #{project.id}"
    )
  end
end
