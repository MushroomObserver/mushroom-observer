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
      namespace(:upload) do |upload|
        div(class: "text-center mb-3") do
          render_upload_image_field(upload)
          render_reuse_image_row
        end
        render_copyright_fields(upload)
      end
    end

    private

    def render_upload_image_field(upload)
      file_component = upload.field(:image).file(
        wrapper_options: { label: false,
                           button_text: "#{image_file_label}..." },
        form: Form::ID
      )
      file_component.with_append { render_file_field_append }
      render(file_component)
    end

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

    def render_copyright_fields(upload)
      div(class: "mb-2") { strong { plain(:image_copyright_holder.l) } }
      render_copyright_warning
      div(class: "form-row align-items-center") do
        div(class: "col-auto") { render_upload_copyright_holder(upload) }
        div(class: "col-auto") { render_upload_year(upload) }
      end
      render_upload_license(upload)
    end

    def render_upload_copyright_holder(upload)
      render(
        upload.field(:copyright_holder).text(
          wrapper_options: { label: :name.ti, inline: true },
          value: @copyright_holder, form: Form::ID
        )
      )
    end

    def render_upload_year(upload)
      render(
        upload.field(:copyright_year).select(
          upload_year_options,
          wrapper_options: { label: :when.ti, inline: true },
          selected: @copyright_year, form: Form::ID
        )
      )
    end

    def render_upload_license(upload)
      # `@licenses` is Rails-shape `[[label, value], ...]` (from
      # `License.available_names_and_ids`); pass through.
      render(upload.field(:license_id).select(
               @licenses,
               wrapper_options: { label: :license.ti },
               selected: @upload_license_id, form: Form::ID
             ))
    end

    def render_copyright_warning
      Help(content: :image_copyright_warning.l, class: "d-block w-100 mt-1")
    end

    def upload_year_options
      (1980..Time.zone.now.year).to_a.reverse.map { |y| [y.to_s, y] }
    end

    def image_file_label
      key = model.image_id ? :upload_new_photo : :upload_photo
      key.l
    end
  end
end
