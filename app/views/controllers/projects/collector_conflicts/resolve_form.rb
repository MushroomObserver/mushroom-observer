# frozen_string_literal: true

module Views::Controllers::Projects::CollectorConflicts
  # One choice for an Occurrence's collector conflict.
  class ResolveForm < ::Components::ApplicationForm
    prop :project, ::Project
    prop :position, Integer
    prop :label, String

    def view_template
      hidden_field("n", value: @position, id: "#{@attributes[:id]}_n")
      hidden_field(:occurrence_id)
      hidden_field(:keep) if model.keep
      submit(@label, size: :sm)
    end

    private

    def form_action
      project_collector_conflict_path(project_id: @project.id)
    end
  end
end
