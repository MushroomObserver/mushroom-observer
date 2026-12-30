# frozen_string_literal: true

module Views::Controllers::Participants
  class New < Views::FullPageBase
    prop :participant, ::Participant

    def view_template
      add_new_title(:create_object, :participant)
      add_context_nav(::Tab::Participant::Index.new)
      container_class(:text)

      render(Form.new(@participant))
    end
  end
end
