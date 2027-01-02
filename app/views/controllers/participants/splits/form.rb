# frozen_string_literal: true

module Views::Controllers::Participants::Splits
  class Form < ::Components::ApplicationForm
    prop :participant, ::Participant

    def view_template
      text_field(:name, label: :participant_split_name.l,
                        data: { autofocus: true })
      render_spellings
      textarea_field(
        :observation_ids, rows: 3, label: :participant_split_observations.l,
                          help: :participant_split_observations_help.l
      )
      textarea_field(:note, label: :participant_log_note.l, rows: 3)
      submit(:participant_split_submit.l, center: true)
    end

    private

    def render_spellings
      spellings = @participant.spellings.to_a
      return if spellings.empty?

      checkbox_field(:spelling_ids,
                     label: :participant_split_spellings.l) do |cb|
        spellings.each do |spelling|
          cb.option(spelling.id) { spelling.spelling }
        end
      end
    end

    def form_action
      participant_split_path(@participant.id)
    end
  end
end
