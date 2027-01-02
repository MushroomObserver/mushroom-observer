# frozen_string_literal: true

# The Occurrences among a Project's Observations whose members tie at
# the strongest source but name different collectors, for an admin to
# settle on the Participants tab.
class Project::CollectorConflicts
  Conflict = Data.define(:occurrence_id, :tied)

  def initialize(project)
    @project = project
  end

  def list
    members_by_occurrence.filter_map do |occurrence_id, members|
      next if members.size < 2

      tied = Occurrence::CollectorRules.new(nil, members:).conflicts
      Conflict.new(occurrence_id:, tied:) if tied.any?
    end
  end

  private

  def members_by_occurrence
    links = collected_links.group_by(&:observation_id)
    members = member_observations.filter_map do |obs|
      next unless links[obs.id]

      Occurrence::CollectorRules::Member.new(observation: obs,
                                             links: links[obs.id])
    end
    members.group_by { |member| member.observation.occurrence_id }
  end

  # Every member of the Occurrences the Project's Observations are in,
  # including members outside the Project.
  def member_observations
    @member_observations ||= observations_in_occurrences
  end

  def observations_in_occurrences
    occurrence_ids = Observation.
                     where(id: ProjectObservation.
                               where(project_id: @project.id).
                               select(:observation_id)).
                     where.not(occurrence_id: nil).select(:occurrence_id)
    Observation.where(occurrence_id: occurrence_ids).order(:id).to_a
  end

  def collected_links
    ObservationParticipant.collected.
      where(observation_id: member_observations.map(&:id)).
      includes(:participant).order(:id)
  end
end
