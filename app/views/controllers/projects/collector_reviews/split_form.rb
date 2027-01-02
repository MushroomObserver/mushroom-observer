# frozen_string_literal: true

module Views::Controllers::Projects::CollectorReviews
  # Split a string naming several people into their Participants.
  class SplitForm < ::Components::ApplicationForm
    prop :project, ::Project
    prop :position, Integer

    def view_template
      hidden_field("n", value: @position, id: "#{@attributes[:id]}_n")
      hidden_field(:text)
      textarea_field(:names,
                     rows: 2, help: :participant_split_text_help.l,
                     label: :participant_split_text.l(text: model.text))
      submit(:participant_split_submit.l, size: :sm)
    end

    private

    def form_action
      split_project_collector_review_path(project_id: @project.id)
    end
  end
end
