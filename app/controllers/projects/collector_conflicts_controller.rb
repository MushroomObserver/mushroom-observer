# frozen_string_literal: true

# A Project's Occurrences whose Observations disagree on the collector,
# one at a time: keep one member's Participants, or everyone named, for
# all of them.
module Projects
  class CollectorConflictsController < ApplicationController
    include ParticipantAdmin

    def show
      conflicts = Project::CollectorConflicts.new(@project).list
      position = position_param.to_i.clamp(0, [conflicts.size - 1, 0].max)
      render(Views::Controllers::Projects::CollectorConflicts::Show.new(
               project: @project, conflict: conflicts[position],
               position:, total: conflicts.size
             ))
    end

    def create
      form = params.fetch(:resolve, {}).permit(:occurrence_id, :keep)
      rules = conflict_rules(form[:occurrence_id])
      if rules
        rules.resolve!(kept_participants(rules, form[:keep]))
        flash_notice(:participant_conflict_resolved.t)
      else
        flash_error(:participant_conflict_gone.t)
      end
      redirect_to(project_collector_conflict_path(project_id: @project.id,
                                                  n: position_param))
    end

    private

    def conflict_rules(occurrence_id)
      project_obs = ProjectObservation.where(project_id: @project.id).
                    select(:observation_id)
      occurrence = Occurrence.joins(:observations).
                   where(observations: { id: project_obs }).
                   find_by(id: occurrence_id.to_i)
      return unless occurrence

      rules = Occurrence::CollectorRules.new(occurrence)
      rules if rules.conflicts.any?
    end

    def kept_participants(rules, keep)
      tied = rules.conflicts
      chosen = tied.find { |member| member.observation.id == keep.to_i }
      (chosen ? [chosen] : tied).flat_map(&:links).map(&:participant).uniq
    end
  end
end
