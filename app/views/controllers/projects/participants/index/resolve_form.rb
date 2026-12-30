# frozen_string_literal: true

module Views::Controllers::Projects::Participants
  class Index
    # One choice for an Occurrence's collector conflict.
    class ResolveForm < ::Components::ApplicationForm
      prop :project, ::Project
      prop :label, String

      def view_template
        hidden_field(:occurrence_id)
        hidden_field(:keep) if model.keep
        submit(@label, size: :sm)
      end

      private

      def form_action
        resolve_project_participants_path(project_id: @project.id)
      end
    end
  end
end
