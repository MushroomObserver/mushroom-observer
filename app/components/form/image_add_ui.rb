# frozen_string_literal: true

# The standard "add an image" row: select button, take-photo button,
# "or", Reuse-modal-trigger button. Shared by all four image-holding
# targets -- Observation's and GlossaryTerm's upload carousel, and
# Project's and Profile's single-image slot.
#
# `always_fresh` on the Reuse trigger re-fetches the modal on every
# open -- the picker's query/pagination can change between opens.
# Nothing attaches until the surrounding form itself is saved; picks
# just stage (into the carousel, or the single slot's hidden
# image_id field).
class Components::Form::ImageAddUI < Components::Base
  prop :target, _Union(::Observation, ::GlossaryTerm, ::User, ::Project)
  prop :upload_controller, String
  # Carousel targets (Observation/GlossaryTerm) upload immediately
  # via a separate request, so their file field's `name=` goes
  # unused and stays unnamespaced (nil here, the default). A
  # single-image target (Project/Profile) submits the file with the
  # rest of its form, so its field needs the record's params key
  # ("project", "user") to namespace it, which also marks it for
  # image-attachment's JS.
  prop :record_param, _Nilable(_Union(String, Symbol)), default: nil
  # A wrapped second line (narrow single-image slots wrap often)
  # otherwise left-aligns within the row's full width.
  prop :centered, _Boolean, default: false

  def view_template
    div(class: class_names("d-flex flex-wrap align-items-center",
                           ("justify-content-center" if @centered))) do
      render_select_button
      render_take_photo_button
      whitespace
      span(class: "mx-2") { plain(:or.l) }
      whitespace
      render_reuse_button
    end
  end

  private

  def render_select_button
    render_upload_field(
      key: :select_images_button, multiple: !single_slot?, capture: nil,
      label: :image_attachment_upload.l, wrap_class: "mb-0"
    )
  end

  # Android's system photo picker has no camera option (iOS builds
  # one into its picker), so a dedicated capture input is the only
  # way to photograph something straight from the form there.
  # `capture` opens the rear camera directly on both platforms --
  # one shot per tap, feeding the same handler as the file picker.
  # No `multiple`: a capture returns a single photo by nature.
  # Hidden on non-touch devices via `.take-photo-field` (see
  # _form_elements.scss) -- desktop browsers ignore `capture` and
  # the button would just duplicate the picker.
  def render_take_photo_button
    render_upload_field(
      key: :take_photo_button, multiple: false, capture: "environment",
      label: :take_photo.l, wrap_class: "mb-0 ml-3 take-photo-field"
    )
  end

  # `key` keeps the select and take-photo fields' auto-derived ids
  # distinct. Single-slot mode also forces their `name=` to the same
  # `[file]` key regardless of `key` -- whichever of the two inputs
  # holds a file is what Images::Uploadable reads, and the other
  # submits empty, so both have to share one name for either pick to
  # arrive under the key the controller reads.
  def render_upload_field(key:, multiple:, capture:, label:, wrap_class:)
    field_proxy = Components::ApplicationForm::FieldProxy.new(
      upload_namespace, key, nil
    )
    render(Components::ApplicationForm::FileField.new(
             field_proxy,
             **upload_name_override,
             multiple: multiple, capture: capture, aria_label: label,
             controller: @upload_controller,
             action: "change->#{@upload_controller}#addSelectedFiles",
             data: upload_data,
             wrapper_options: { label: false, button_text: label,
                                wrap_class: wrap_class }
           ))
  end

  def single_slot?
    @record_param.present?
  end

  def upload_namespace
    single_slot? ? "#{@record_param}[image]" : ""
  end

  def upload_name_override
    single_slot? ? { name: "#{upload_namespace}[file]" } : {}
  end

  def upload_data
    single_slot? ? { image_attachment_target: "upload" } : {}
  end

  # Opens the Reuse picker inline (ReusePanelHost/
  # form-images--reuse-panel_controller.js), not a modal -- the click
  # is caught by the ancestor wrapper's #open action.
  def render_reuse_button
    Button(
      type: :get,
      name: :image_attachment_reuse.l,
      target: images_reuse_path(
        target_type: @target.class.name,
        target_id: @target.persisted? ? @target.id : nil
      ),
      icon: :reuse,
      show_label: :always,
      variant: :default,
      data: { action: "click->form-images--reuse-panel#open:prevent" }
    )
  end
end
