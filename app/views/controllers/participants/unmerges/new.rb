# frozen_string_literal: true

module Views::Controllers::Participants::Unmerges
  # Undo the latest merge of this Participant.
  class New < Views::FullPageBase
    prop :participant, ::Participant

    def view_template
      add_page_title(:participant_unmerge_title.t(name: @participant.name))
      add_context_nav(::Tab::Participant::Show.new(participant: @participant))
      container_class(:text)

      p { plain(:participant_unmerge_help.l) }
      render(Form.new(FormObject::ParticipantUnmerge.new,
                      participant: @participant))
    end
  end
end
