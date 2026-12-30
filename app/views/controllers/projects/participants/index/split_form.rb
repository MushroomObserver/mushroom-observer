# frozen_string_literal: true

module Views::Controllers::Projects::Participants
  class Index
    # Split a string naming several people into their Participants.
    class SplitForm < ::Components::ApplicationForm
      prop :project, ::Project

      def view_template
        hidden_field(:text)
        textarea_field(:names,
                       rows: 2, help: :participant_split_text_help.l,
                       label: :participant_split_text.l(text: model.text))
        submit(:participant_split_submit.l, size: :sm)
      end

      private

      def form_action
        split_project_participants_path(project_id: @project.id)
      end
    end
  end
end
