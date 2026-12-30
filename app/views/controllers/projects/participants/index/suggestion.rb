# frozen_string_literal: true

module Views::Controllers::Projects::Participants
  class Index
    # One suggested match: the person the strings seem to name (or none
    # on the Project), the strings with how many Observations show each,
    # and what an admin can do with them.
    class Suggestion < Views::Base
      SEVERAL_PEOPLE = ::Project::ParticipantSuggestions::SEVERAL_PEOPLE

      prop :project, ::Project
      prop :group, ::Project::ParticipantSuggestions::Group
      prop :index, Integer

      def view_template
        Panel(id: "participant_suggestion_#{@index}",
              class: "participant-suggestion") do |panel|
          panel.with_heading { plain(heading) }
          panel.with_body do
            render(AttachForm.new(FormObject::ParticipantAttach.new(
                                    texts: texts, name: @group.default_name
                                  ),
                                  project: @project, group: @group,
                                  id: "participant_attach_#{@index}"))
            render_text_actions
          end
        end
      end

      private

      def heading
        candidate = @group.candidate
        return :participant_suggestion_unmatched.l unless candidate

        :participant_suggestion_heading.l(
          name: candidate.name,
          reason: :"participant_reason_#{@group.reason}".l
        )
      end

      def texts = @group.texts.map(&:first)

      # Per-string actions that each need their own form, so they sit
      # after the attach form rather than inside it.
      def render_text_actions
        texts.each_with_index do |text, idx|
          other = distinct_from(text)
          splittable = text.match?(SEVERAL_PEOPLE)
          next unless other || splittable

          div(class: "participant-text-actions mt-2") do
            render_distinguish(text, other, idx) if other
            render_split(text, idx) if splittable
          end
        end
      end

      def distinct_from(text)
        other = @group.candidate&.name || texts.first
        other unless other.casecmp?(text)
      end

      def render_distinguish(text, other, idx)
        render(DistinguishForm.new(
                 FormObject::ParticipantDistinguish.new(text:, other:),
                 project: @project, id: form_id("distinguish", idx)
               ))
      end

      def render_split(text, idx)
        form = FormObject::ParticipantSplitText.new(text:,
                                                    names: names_in(text))
        render(SplitForm.new(form, project: @project,
                                   id: form_id("split", idx)))
      end

      def form_id(kind, idx) = "participant_#{kind}_#{@index}_#{idx}"

      # "Beth and Andrew Karwowski" => "Beth\nAndrew Karwowski", for the
      # admin to correct.
      def names_in(text)
        text.split(SEVERAL_PEOPLE).map(&:strip).compact_blank.join("\n")
      end
    end
  end
end
