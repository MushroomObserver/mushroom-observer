# frozen_string_literal: true

module Views::Controllers::Participants::Merges
  class Form < ::Components::ApplicationForm
    prop :participant, ::Participant

    def view_template
      text_field(:into, label: :participant_merge_into.l,
                        help: :participant_merge_into_help.l,
                        data: { autofocus: true })
      textarea_field(:note, label: :participant_log_note.l, rows: 3)
      submit(:participant_merge.l, center: true)
    end

    private

    def form_action
      participant_merge_path(@participant.id)
    end
  end
end
