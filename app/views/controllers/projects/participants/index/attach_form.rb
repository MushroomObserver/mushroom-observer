# frozen_string_literal: true

module Views::Controllers::Projects::Participants
  class Index
    # Attach a suggestion's strings to the suggested Participant, or to
    # a new one. Each button says how many Observations it changes.
    class AttachForm < ::Components::ApplicationForm
      prop :project, ::Project
      prop :group, ::Project::ParticipantSuggestions::Group

      def view_template
        checkbox_field(:texts, label: :participant_suggestion_texts.l) do |cb|
          @group.texts.each do |text, count|
            cb.option(text) do
              "#{text} (#{:participant_observation_count.l(count:)})"
            end
          end
        end
        render_candidate if @group.candidate
        text_field(:name, label: :participant_new_name.l)
        submit(:participant_create_and_attach.l(count: total),
               name: "attach[new]")
      end

      private

      def total = @group.observation_count

      def render_candidate
        hidden_field(:candidate, value: candidate_key)
        submit(:participant_attach_to.l(name: @group.candidate.name,
                                        count: total),
               name: "attach[use]", class: "mb-3")
      end

      def candidate_key
        row = @group.candidate
        row.participant ? "p#{row.participant.id}" : "u#{row.user.id}"
      end

      def form_action
        attach_project_participants_path(project_id: @project.id)
      end
    end
  end
end
