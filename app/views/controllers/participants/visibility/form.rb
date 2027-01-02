# frozen_string_literal: true

module Views::Controllers::Participants::Visibility
  class Form < ::Components::ApplicationForm
    prop :participant, ::Participant

    def view_template
      textarea_field(:note, label: :participant_log_note.l, rows: 3,
                            data: { autofocus: true })
      submit(button_label, center: true)
    end

    private

    def form_action
      participant_visibility_path(@participant.id)
    end

    def button_label
      @participant.hidden ? :unhide_participant.t : :hide_participant.t
    end
  end
end
