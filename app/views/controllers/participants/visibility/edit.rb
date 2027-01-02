# frozen_string_literal: true

module Views::Controllers::Participants::Visibility
  # Hide or unhide a Participant, with the note the change log keeps.
  class Edit < Views::FullPageBase
    prop :participant, ::Participant

    def view_template
      add_page_title(title)
      add_context_nav(::Tab::Participant::Index.new)
      container_class(:text)

      p { plain(explanation) }
      render(Form.new(FormObject::ParticipantVisibility.new,
                      participant: @participant))
    end

    private

    def title
      return :unhide_participant_title.t(name: @participant.name) if hidden?

      :hide_participant_title.t(name: @participant.name)
    end

    def hidden?
      @participant.hidden
    end

    def explanation
      return :unhide_participant_help.l if @participant.hidden

      :hide_participant_help.l
    end
  end
end
