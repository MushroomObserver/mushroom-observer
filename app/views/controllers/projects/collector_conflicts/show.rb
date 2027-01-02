# frozen_string_literal: true

module Views::Controllers::Projects::CollectorConflicts
  # One Occurrence at a time whose Observations, from equally strong
  # sources, name different collectors.
  class Show < Views::FullPageBase
    prop :project, ::Project
    prop :conflict, _Nilable(::Project::CollectorConflicts::Conflict)
    prop :position, Integer
    prop :total, Integer

    def view_template
      container_class(:wide)
      add_project_banner(@project)

      ContentPadded do
        h4 { plain(:participant_conflicts.l) }
        render_back
        next render_none unless @conflict

        render_conflict
      end
    end

    private

    def render_conflict
      render(Views::Controllers::Projects::CollectorReviews::Pager.new(
               position: @position, total: @total,
               path: method(:step_path).to_proc
             ))
      p(class: "help-note") { plain(:participant_conflicts_help.l) }
      render(Conflict.new(project: @project, conflict: @conflict,
                          position: @position))
    end

    def render_back
      p do
        Link(type: :get, name: :collector_review_back.l,
             target: project_participants_path(project_id: @project.id))
      end
    end

    def render_none
      p(id: "collector_conflict_none") do
        plain(:collector_conflict_none.l)
      end
    end

    def step_path(position)
      project_collector_conflict_path(project_id: @project.id, n: position)
    end
  end
end
