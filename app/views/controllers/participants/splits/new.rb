# frozen_string_literal: true

module Views::Controllers::Participants::Splits
  # Split this Participant: a new one takes chosen spellings and
  # Observations.
  class New < Views::FullPageBase
    prop :participant, ::Participant

    def view_template
      add_page_title(:participant_split_title.t(name: @participant.name))
      add_context_nav(::Tab::Participant::Show.new(participant: @participant))
      container_class(:text)

      p { plain(:participant_split_help.l) }
      render(Form.new(FormObject::ParticipantSplit.new,
                      participant: @participant))
    end
  end
end
