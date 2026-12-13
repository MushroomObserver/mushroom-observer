# frozen_string_literal: true

module Views::Controllers::Account::Profile
  # Image-related fields for the profile edit page: upload, reuse
  # link, copyright/license -- rendered in the right column, under
  # the current image. Not a `<form>` -- `around_template` skips
  # Superform's form tag entirely, and every field carries an
  # explicit `form: Form::ID` so it still submits as part of that
  # other component's `<form>` (HTML5's cross-form `form=` attribute),
  # despite not being a DOM descendant of it. This lets the upload
  # fields sit in a different column than the rest of the form
  # without a nested `<form>` (the "Remove photo" button needs a
  # `button_to`-rendered `<form>`, which can't nest inside another
  # one -- see Form's doc comment).
  class ImageFieldsForm < ::Components::ApplicationForm
    prop :copyright_holder, String
    prop :copyright_year, Integer
    prop :licenses, _Array(_Tuple(String, Integer))
    prop :upload_license_id, _Nilable(Integer)

    def around_template
      yield
    end

    def view_template
      namespace(:image) do |image|
        div(class: "text-center mb-3") do
          render_upload_image_field(image.field(:upload),
                                    "#{image_file_label}...",
                                    form: Form::ID) do
            render_file_field_append
          end
          render_reuse_image_row
        end
        render_copyright_fields(
          image,
          { copyright_holder: @copyright_holder,
            copyright_year: @copyright_year,
            licenses: @licenses, upload_license_id: @upload_license_id },
          form: Form::ID
        )
      end
    end

    private

    def render_file_field_append
      Help(element: :span, content: "(33%)", class: "ml-2")
    end

    def render_reuse_image_row
      tab = ::Tab::Account::ReuseProfileImage.new(user: model)
      div(class: "d-flex justify-content-center align-items-center mt-2") do
        plain(:or.l)
        whitespace
        Button(type: :get, name: tab.title, target: tab.path,
               icon: tab.html_options[:icon], show_label: :always,
               class: "ml-2")
      end
    end

    def image_file_label
      key = model.image_id ? :upload_new_photo : :upload_photo
      key.l
    end
  end
end
