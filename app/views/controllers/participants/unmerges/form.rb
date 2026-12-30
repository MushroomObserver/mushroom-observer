# frozen_string_literal: true

module Views::Controllers::Participants::Unmerges
  class Form < ::Components::ApplicationForm
    prop :participant, ::Participant

    def view_template
      textarea_field(:note, label: :participant_log_note.l, rows: 3,
                            data: { autofocus: true })
      submit(:participant_unmerge.l, center: true)
    end

    private

    def form_action
      participant_unmerge_path(@participant.id)
    end
  end
end
