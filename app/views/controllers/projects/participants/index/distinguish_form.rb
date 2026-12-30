# frozen_string_literal: true

module Views::Controllers::Projects::Participants
  class Index
    # Mark a string as a different person from the one suggested, so
    # the pair stops being suggested.
    class DistinguishForm < ::Components::ApplicationForm
      prop :project, ::Project

      def view_template
        hidden_field(:text)
        hidden_field(:other)
        submit(:participant_not_same.l(one: model.text, two: model.other),
               size: :sm)
      end

      private

      def form_action
        distinguish_project_participants_path(project_id: @project.id)
      end
    end
  end
end
