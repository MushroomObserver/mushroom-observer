# frozen_string_literal: true

module Views::Controllers::Participants
  class Edit < Views::FullPageBase
    prop :participant, ::Participant

    def view_template
      add_edit_title(@participant)
      add_context_nav(::Tab::Participant::Index.new)
      container_class(:text)

      render(Form.new(@participant))
    end
  end
end
