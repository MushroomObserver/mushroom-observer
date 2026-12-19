# frozen_string_literal: true

class Components::ApplicationForm < Superform::Rails::Form
  # Mixin providing image-upload form helpers.
  # Included by Components::ApplicationForm; requires the including class
  # to provide Superform's +namespace+, +field+, and +render+ methods.
  module UploadHelpers
    # Renders image upload fields in an :image namespace.
    # Creates params[:model][:image][:upload], etc. (nested under form model)
    # Pass a block to render content in the file field's append slot.
    def upload_fields(file_field_label: :image.ti, **args, &append_block)
      args => {
        copyright_holder:, copyright_year:, licenses:, upload_license_id:
      }

      namespace(:image) do |image|
        render_upload_image_field(image.field(:upload), file_field_label,
                                  &append_block)
        render_copyright_fields(
          image,
          { copyright_holder:, copyright_year:, licenses:,
            upload_license_id: }
        )
      end
    end

    # Composes the full select -> preview -> copyright-fields -> confirm
    # block for a staged async image upload (see
    # image-attachment_controller.js). Not part of the form's bound
    # namespace -- the controls submit via a manual fetch to
    # `Images::UploadsController#create`, keyed by `target_type:`/
    # `target_id:`. The caller wraps this, and whatever current-image or
    # gallery display it's paired with, in a
    # `data: { controller: "image-attachment" }` element -- both the
    # select/confirm controls here and that display's remove button act
    # within one controller scope.
    def staged_upload_fields(target_type:, target_id:, file_field_label:,
                             **args, &append_block)
      args => {
        copyright_holder:, copyright_year:, licenses:, upload_license_id:
      }
      multiple = args.fetch(:multiple, false)
      upload_button_label = args.fetch(:upload_button_label, :upload.t)

      render_staged_select_button(file_field_label, multiple: multiple,
                                  &append_block)
      render_staged_upload_fields(
        { target_type:, target_id:, copyright_holder:, copyright_year:,
          licenses:, upload_license_id:, upload_button_label: }
      )
    end

    # Creates a namespace for image fields indexed by image ID.
    # Generates params like: observation[good_image][123][notes]
    # @param type [Symbol] :good_image or :image (for existing vs new uploads)
    # @param image_id [Integer, String] the image ID
    # @yield [namespace] the nested namespace for field building
    def image_namespace(type, image_id, &block)
      namespace(type) do |type_ns|
        type_ns.namespace(image_id.to_s, &block)
      end
    end

    private

    # `field` is anything implementing FieldFactoryMethods -- a bound
    # Superform field (`namespace.field(:x)`) or a standalone
    # `FieldProxy` for a field that isn't part of this form's submission.
    # Either way `.file`/`.text`/`.select` render the same Bootstrap
    # markup. Extra kwargs (`form:`, `data:`, `multiple:`, ...) forward
    # straight to the field tag.
    def render_upload_image_field(field, button_text, wrapper_options: {},
                                  **attrs, &append_block)
      file_component = field.file(
        wrapper_options: { label: false, button_text: button_text,
                           **wrapper_options },
        **attrs
      )
      file_component.with_append(&append_block) if append_block
      render(file_component)
    end

    def render_copyright_fields(image, fields, **attrs)
      div(class: "mb-2") { strong { plain(:image_copyright_holder.l) } }
      render_copyright_warning
      render_holder_and_year_row(image, fields, **attrs)
      render_upload_license(image.field(:license_id), fields[:licenses],
                            fields[:upload_license_id], **attrs)
    end

    def render_holder_and_year_row(image, fields, **attrs)
      div(class: "form-row align-items-center") do
        div(class: "col-auto") do
          render_upload_copyright_holder(image.field(:copyright_holder),
                                         fields[:copyright_holder], **attrs)
        end
        div(class: "col-auto") do
          render_upload_year(image.field(:copyright_year),
                             fields[:copyright_year], **attrs)
        end
      end
    end

    def render_upload_copyright_holder(field, holder, **attrs)
      render(
        field.text(
          wrapper_options: { label: :name.ti, inline: true },
          value: holder, **attrs
        )
      )
    end

    def render_upload_year(field, year, **attrs)
      render(
        field.select(
          upload_year_options,
          wrapper_options: { label: :when.ti, inline: true },
          selected: year, **attrs
        )
      )
    end

    def render_upload_license(field, licenses, selected_id, **attrs)
      # `licenses` is Rails-shape `[[label, value], ...]` (from
      # `License.available_names_and_ids`); pass through.
      render(field.select(
               licenses,
               wrapper_options: { label: :license.ti },
               selected: selected_id, **attrs
             ))
    end

    def render_copyright_warning
      Help(content: :image_copyright_warning.l, class: "d-block w-100 mt-1")
    end

    def upload_year_options
      (1980..Time.zone.now.year).to_a.reverse.map { |y| [y.to_s, y] }
    end

    ############################################################################
    # Staged (select -> preview -> confirm) upload fields, backing
    # `staged_upload_fields` above.

    def render_staged_select_button(file_field_label, multiple:,
                                    &append_block)
      field = staged_image_field_proxy(:upload)
      render_upload_image_field(
        field, file_field_label,
        wrapper_options: { wrap_class: "mb-0 d-inline-block" },
        multiple: multiple,
        aria_label: file_field_label,
        controller: "image-attachment",
        action: "change->image-attachment#select",
        data: { image_attachment_target: "upload" },
        &append_block
      )
    end

    def render_staged_upload_fields(fields)
      fields => {
        target_type:, target_id:, copyright_holder:, copyright_year:,
        licenses:, upload_license_id:, upload_button_label:
      }
      div(class: "d-none mt-2",
          data: { image_attachment_target: "uploadFields" }) do
        div(data: { image_attachment_target: "preview" })
        div(class: "mb-2") { strong { plain(:image_copyright_holder.l) } }
        render_copyright_warning
        render_staged_holder_and_year_fields(copyright_holder, copyright_year)
        render_upload_license(
          staged_image_field_proxy(:license_id), licenses, upload_license_id,
          data: { image_attachment_target: "license" }
        )
        render_staged_confirm_button(target_type, target_id,
                                     upload_button_label)
      end
    end

    def render_staged_holder_and_year_fields(copyright_holder, copyright_year)
      div(class: "form-row align-items-center") do
        div(class: "col-auto") do
          render_upload_copyright_holder(
            staged_image_field_proxy(:copyright_holder), copyright_holder,
            data: { image_attachment_target: "copyrightHolder" }
          )
        end
        div(class: "col-auto") do
          render_upload_year(
            staged_image_field_proxy(:copyright_year), copyright_year,
            data: { image_attachment_target: "copyrightYear" }
          )
        end
      end
    end

    def render_staged_confirm_button(target_type, target_id, label)
      url = Rails.application.routes.url_helpers.upload_image_path(
        target_type: target_type, target_id: target_id
      )
      Button(
        name: label,
        class: "mt-2",
        data: {
          action: "image-attachment#confirmUpload",
          image_attachment_url_param: url
        }
      )
    end

    # Not bound to this form's namespace -- the staged upload controls
    # submit via a manual fetch instead.
    def staged_image_field_proxy(key)
      Components::ApplicationForm::FieldProxy.new("image", key, nil)
    end
  end
end
