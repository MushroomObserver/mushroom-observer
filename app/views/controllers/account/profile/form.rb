# frozen_string_literal: true

module Views::Controllers::Account::Profile
  # Form for the text half of the profile edit page: name, location,
  # notes, mailing address. Rendered by the account/profile
  # controller's `edit.rb`, in the left column.
  #
  # The image-related fields (upload, copyright/license) submit as
  # part of this same form via `form: ID` on each field, even though
  # they're rendered by a separate component (ImageFieldsForm) in the
  # right column -- see that class for why.
  class Form < ::Components::ApplicationForm
    ID = "account_profile_form"

    def initialize(model, **)
      super(model, id: ID, **)
    end

    def around_template
      @attributes[:enctype] = "multipart/form-data"
      super
    end

    def form_action
      account_profile_path
    end

    def view_template
      super do
        render_name_field
        render_place_name_field
        render_notes_field
        render_mailing_address_field
        submit(:update.ti, center: true)
      end
    end

    private

    def render_name_field
      text_field(:name, label: :name.ti)
    end

    def render_place_name_field
      autocompleter_field(:place_name, type: :location,
                                       label: :profile_location,
                                       label_appends: "(33%)",
                                       hidden_name: :location_id,
                                       hidden_value: model.location_id)
    end

    def render_notes_field
      textarea_field(:notes, label: :profile_notes,
                             rows: 10, label_appends: "(33%)")
    end

    def render_mailing_address_field
      textarea_field(:mailing_address,
                     label: :profile_mailing_address, rows: 5)
    end
  end
end
