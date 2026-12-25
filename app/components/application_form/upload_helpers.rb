# frozen_string_literal: true

class Components::ApplicationForm < Superform::Rails::Form
  # Mixin providing image-upload form helpers.
  # Included by Components::ApplicationForm; requires the including class
  # to provide Superform's +namespace+, +field+, and +render+ methods.
  module UploadHelpers
    # Composes the full select -> preview -> copyright-fields -> confirm
    # block for a persisted record (GlossaryTerm/User/Project) whose
    # confirm button fires a turbo-stream request to
    # `Images::UploadsController#create`, keyed by `target_type:`/
    # `target_id:` (see image-attachment_controller.js). Not part of the
    # form's bound namespace. The caller wraps this, and whatever
    # current-image or gallery display it's paired with, in a
    # `data: { controller: "image-attachment" }` element -- both the
    # select/confirm controls here and that display's remove button act
    # within one controller scope.
    def turbo_upload_fields(target_type:, target_id:, file_field_label:,
                            **args, &append_block)
      args => {
        copyright_holder:, copyright_year:, licenses:, upload_license_id:
      }
      multiple = args.fetch(:multiple, false)
      upload_button_label = args.fetch(:upload_button_label, :upload.t)
      preview_class = args[:preview_class]

      render_select_button(file_field_label, multiple: multiple,
                           &append_block)
      render_turbo_upload_fields(
        { target_type:, target_id:, copyright_holder:, copyright_year:,
          licenses:, upload_license_id:, upload_button_label:,
          preview_class:, multiple: }
      )
    end

    # Composes select -> preview -> copyright-fields for a single image
    # on a brand new record (e.g. a new GlossaryTerm/Project) that has
    # no id yet to attach against. The file submits as a plain part of
    # `field_namespace`'s create request (e.g. "project[image]") -- the
    # controller builds and attaches the Image once the record saves,
    # the same shape ObservationsController's create form uses for a
    # new image. `image_id_field_name`/`image_id_value` carry an
    # unattached image's id forward across a failed submission's
    # reload, since a file input can't be repopulated.
    def new_record_upload_fields(field_namespace:, file_field_label:,
                                 image_id_field_name:, image_id_value: nil,
                                 **args, &append_block)
      args => {
        copyright_holder:, copyright_year:, licenses:, upload_license_id:
      }

      render_select_button(
        file_field_label, multiple: false, namespace: field_namespace,
        &append_block
      )
      div(class: "d-none mt-2",
          data: { image_attachment_target: "uploadFields" }) do
        render_upload_fields_body(
          { copyright_holder:, copyright_year:, licenses:,
            upload_license_id:, preview_class: args[:preview_class],
            multiple: false, namespace: field_namespace }
        )
      end
      hidden_field(image_id_field_name, value: image_id_value)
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

    def render_select_button(file_field_label, multiple:,
                             namespace: "image", &append_block)
      field = upload_field_proxy(:upload, namespace: namespace)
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

    def render_turbo_upload_fields(fields)
      fields => {
        target_type:, target_id:, copyright_holder:, copyright_year:,
        licenses:, upload_license_id:, upload_button_label:, preview_class:,
        multiple:
      }
      div(class: "d-none mt-2",
          data: { image_attachment_target: "uploadFields" }) do
        render_upload_fields_body(
          { copyright_holder:, copyright_year:, licenses:,
            upload_license_id:, preview_class:, multiple:,
            namespace: "image" }
        )
        render_turbo_confirm_button(target_type, target_id,
                                    upload_button_label)
      end
    end

    # `preview_class:` shapes the not-yet-uploaded preview image
    # (mo/_images.scss) -- pass "banner-image-wrap" for a target
    # whose current-image display crops to that shape (Project).
    # `multiple:` picks the singular/plural copyright heading.
    # `namespace:` is "image" for the turbo-stream (separate-request)
    # flow, or the record's param path (e.g. "project[image]") for
    # the new-record (same-request) flow.
    def render_upload_fields_body(fields)
      fields => {
        copyright_holder:, copyright_year:, licenses:, upload_license_id:,
        preview_class:, multiple:, namespace:
      }
      div(class: preview_class, data: { image_attachment_target: "preview" })
      heading = if multiple
                  :image_copyright_holder_multiple.l
                else
                  :image_copyright_holder.l
                end
      div(class: "mb-2") { strong { plain(heading) } }
      render_copyright_warning
      render_holder_and_year_fields(copyright_holder, copyright_year,
                                    namespace: namespace)
      render_upload_license(
        upload_field_proxy(:license_id, namespace: namespace),
        licenses, upload_license_id,
        data: { image_attachment_target: "license" }
      )
    end

    def render_holder_and_year_fields(copyright_holder, copyright_year,
                                      namespace: "image")
      div(class: "form-row align-items-center") do
        div(class: "col-auto") do
          render_upload_copyright_holder(
            upload_field_proxy(:copyright_holder, namespace: namespace),
            copyright_holder,
            data: { image_attachment_target: "copyrightHolder" }
          )
        end
        div(class: "col-auto") do
          render_upload_year(
            upload_field_proxy(:copyright_year, namespace: namespace),
            copyright_year,
            data: { image_attachment_target: "copyrightYear" }
          )
        end
      end
    end

    def render_turbo_confirm_button(target_type, target_id, label)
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

    # Not bound to this form's namespace -- the turbo-stream upload
    # controls submit via a manual fetch instead. `namespace:` nests
    # it under the record's params instead (e.g. "project[image]")
    # for the new-record flow.
    def upload_field_proxy(key, namespace: "image")
      Components::ApplicationForm::FieldProxy.new(namespace, key, nil)
    end
  end
end
