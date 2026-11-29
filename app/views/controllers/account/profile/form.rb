# frozen_string_literal: true

module Views::Controllers::Account::Profile
  # Form for editing a user's profile. Rendered by the
  # account/profile controller's `edit.rb`. Renders name,
  # location, notes, image upload, and mailing address fields. Upload
  # fields are nested under user[upload][...] via ApplicationForm's
  # UploadHelpers (namespace(:upload) inside the user form).
  class Form < ::Components::ApplicationForm
    prop :copyright_holder, String
    prop :copyright_year, Integer
    prop :licenses, _Array(_Tuple(String, Integer))
    prop :upload_license_id, _Nilable(Integer)

    def initialize(model, **)
      super(model, id: "account_profile_form", **)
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
        render_upload_fields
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

    # Inlined, not called via `upload_fields`, so the reuse-image row
    # can sit between the file field and the copyright fields.
    def render_upload_fields
      namespace(:upload) do |upload|
        render_upload_image_field(upload, image_file_label) do
          render_file_field_append
        end
        render_reuse_image_row
        render_upload_copyright_holder(upload, @copyright_holder)
        render_upload_year(upload, @copyright_year)
        render_upload_license(upload, @licenses, @upload_license_id)
      end
    end

    def render_mailing_address_field
      textarea_field(:mailing_address,
                     label: :profile_mailing_address, rows: 5)
    end

    def render_file_field_append
      Help(element: :span, content: "(33%)", class: "ml-2")
    end

    def render_reuse_image_row
      tab = ::Tab::Account::ReuseProfileImage.new(user: model)
      div(class: "d-flex align-items-center mt-3") do
        plain(:or.l)
        whitespace
        Button(type: :get, name: tab.title, target: tab.path,
               icon: tab.html_options[:icon], show_label: :always)
      end
    end

    def image_file_label
      key = model.image_id ? :upload_new_photo : :upload_photo
      key.l
    end
  end
end
