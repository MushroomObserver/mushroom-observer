# frozen_string_literal: true

module Views::Controllers::Account::Profile
  # Staged (select -> preview -> confirm) image upload for the
  # profile edit page's right column, plus the reuse-an-existing-
  # image link -- rendered under CurrentImage, inside the same
  # `data: { controller: "image-attachment" }` wrapper (see Edit).
  # Not a `<form>` -- `around_template` skips Superform's form tag
  # entirely; the upload submits via a manual fetch to
  # Images::UploadsController#create, not as part of the page's main
  # Form submission.
  class ImageFieldsForm < ::Components::ApplicationForm
    prop :copyright_holder, String
    prop :copyright_year, Integer
    prop :licenses, _Array(_Tuple(String, Integer))
    prop :upload_license_id, _Nilable(Integer)

    def around_template
      yield
    end

    def view_template
      div(class: "text-center mb-3") do
        render_reuse_image_button
        whitespace
        staged_upload_fields(
          target_type: "User", target_id: model.id,
          file_field_label: "#{image_file_label}...",
          copyright_holder: @copyright_holder,
          copyright_year: @copyright_year,
          licenses: @licenses, upload_license_id: @upload_license_id
        ) { render_file_field_append }
      end
    end

    private

    def render_file_field_append
      Help(element: :span, content: "(33%)", class: "ml-2")
    end

    def render_reuse_image_button
      tab = ::Tab::Account::ReuseProfileImage.new(user: model)
      Button(type: :get, name: tab.title, target: tab.path,
             icon: tab.html_options[:icon], show_label: :always)
    end

    def image_file_label
      key = model.image_id ? :upload_new_photo : :upload_photo
      key.l
    end
  end
end
