# frozen_string_literal: true

#  = Project::AutoAdder
#
#  Files the Observations an action turned up into the projects whose
#  admins asked to take in whatever matches them (#5853).
#
#  This rides the flush ProjectAlert::Collector already does at the
#  end of an action, so an Observation joins as soon as the action
#  that made it finishes. The iNaturalist half of the same idea waits
#  on a ten-minute cycle because iNaturalist has to be asked; MO
#  knows as it happens.
#
#  What a project takes in this way it takes in with nobody watching,
#  so it arrives unreviewed, for the project's Unreviewed tab.
class Project::AutoAdder
  def self.add(observations)
    new(observations).add
  end

  def initialize(observations)
    @ids = Array(observations).compact.map(&:id).uniq
  end

  def add
    return if @ids.empty?

    Project.adding_automatically.find_each { |project| add_to(project) }
  end

  private

  # The candidates the project's page lists, narrowed to what this
  # action turned up: matching, not already a member, and not one a
  # coordinator said does not belong.
  def add_to(project)
    matching = Observation.project_new_candidates(project).
               where(id: @ids).pluck(:id)
    return if matching.empty?

    project.bulk_add_observations(matching, unreviewed: true)
  end
end
