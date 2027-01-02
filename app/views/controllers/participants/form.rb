# frozen_string_literal: true

module Views::Controllers::Participants
  # Create or edit a Participant: name, MO account, iNat handle and the
  # spellings seen for them, one a line.
  class Form < ::Components::ApplicationForm
    def view_template
      text_field(:name, label: :participant_name.l, data: { autofocus: true })
      autocompleter_field(:user_login, type: :user,
                                       value: model.user&.login,
                                       label: :participant_account.l,
                                       help: :participant_account_help.l)
      render_inat_handle
      textarea_field(:spellings, value: spelling_lines, rows: 6,
                                 label: :participant_spellings.l,
                                 help: :participant_spellings_help.l)
      submit(:save.ti, center: true)
    end

    private

    def form_action
      return participants_path unless model.persisted?

      participant_path(model.id)
    end

    # With an account, the handle is the User's, so it isn't edited here.
    def render_inat_handle
      if model.user
        static_field(:inat_username, label: :participant_inat_handle.l,
                                     value: model.inat_handle.to_s)
      else
        text_field(:inat_username, label: :participant_inat_handle.l,
                                   help: :participant_inat_handle_help.l)
      end
    end

    def spelling_lines
      model.spellings.map(&:spelling).join("\n")
    end
  end
end
