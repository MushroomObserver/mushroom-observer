# frozen_string_literal: true

module Views::Controllers::Participants::Merges
  # Merge this Participant into another.
  class New < Views::FullPageBase
    prop :participant, ::Participant

    def view_template
      add_page_title(:participant_merge_title.t(name: @participant.name))
      add_context_nav(::Tab::Participant::Show.new(participant: @participant))
      container_class(:text)

      p { plain(:participant_merge_help.l) }
      render(Form.new(FormObject::ParticipantMerge.new,
                      participant: @participant))
    end
  end
end
