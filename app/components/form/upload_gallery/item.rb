# frozen_string_literal: true

# Inner content of a single editable image-upload slide. The outer
# `<div class="item …">` wrapper is owned by `Components::Carousel`
# via `c.item(...) { render(this) }` and carries the upload/
# EXIF-controller target plus `data-image-uuid`/`data-image-status`/
# `data-geocode`. This component emits the image column, form
# column, and control buttons inside it.
#
# Layout:
# - Left column: image preview
# - Right column: form fields + camera info
# - Top-left overlay: set-as-thumbnail button
# - Top-right overlay: remove button, suppressed for sibling images
#
# @example
#   render Components::Form::UploadGallery::Item.new(
#     user: @user,
#     image: @image,
#     upload: false,
#     obs_thumb_id: 123,
#     camera_info: { lat: "45.5", lng: "-122.6" }
#   )
class Components::Form::UploadGallery::Item < Components::Image::Base
  prop :upload, _Boolean, default: false
  prop :obs_thumb_id, _Nilable(::Integer), default: nil
  prop :camera_info, ::Hash, default: -> { {} }
  prop :sibling, _Boolean, default: false
  prop :record_param, ::String, default: "observation"
  prop :upload_controller, ::String, default: "form-images--observation"
  prop :exif_controller, _Nilable(::String), default: "form-images--exif"
  prop :year_only, _Boolean, default: false

  def initialize(upload: false, obs_thumb_id: nil, camera_info: {}, **props)
    props[:size] ||= :large
    props[:fit] ||= :contain
    extra_classes = "carousel-image"
    extra_classes += " set-src" if upload
    props[:extra_classes] ||= extra_classes
    super
  end

  def view_template
    @img_instance, @img_id = extract_image_and_id
    @img_id ||= "img_id_missing" if @upload
    @img_id = @img_id.id if @img_id.is_a?(::Image)
    @data = build_render_data(@img_instance, @img_id)

    Row(class: "no-gutters") do
      render_image_column
      render_form_column
      render_control_buttons
    end
  end

  private

  def render_image_column
    Column(xs: 12, md: 6) do
      div(class: "image-position") do
        img(
          src: @data[:img_src],
          alt: @notes,
          class: @data[:img_class],
          data: @data[:img_data]
        )
        render_upload_status_overlay if @upload
      end
    end
  end

  # A spinner, swapped to a checkmark on success, hidden until the
  # image-upload JS shows it. Both icons are pre-rendered
  # server-side. JS only toggles visibility by class.
  def render_upload_status_overlay
    div(class: "upload-status-overlay ab-fab d-none",
        data: { "#{@upload_controller}-target": "uploadStatus" }) do
      Icon(type: :spinner, class: "spinner-right upload-status-spinner")
      Icon(type: :check, class: "upload-status-check d-none")
    end
  end

  # A sibling image belongs to another occurrence member, an iNat
  # reflection. Its fields aren't editable here, but the camera-info
  # panel still shows, so the editor can copy its location via
  # "Use this info".
  def render_form_column
    Column(xs: 12, md: 6) do
      div(class: "form-panel") do
        unless @sibling
          render(Components::Form::UploadGallery::Fields.new(
                   user: @user,
                   image: @img_instance,
                   img_id: @img_id,
                   upload: @upload,
                   record_param: @record_param,
                   year_only: @year_only
                 ))
        end

        render_camera_info
      end
    end
  end

  # Skipped when this gallery has no EXIF wiring. GlossaryTerm's
  # images have no camera/GPS data to show.
  def render_camera_info
    return unless @exif_controller

    render(Components::Form::CameraInfo.new(
             img_id: @img_id,
             upload: @upload,
             **@camera_info
           ))
  end

  def render_control_buttons
    render_thumbnail_button
    render_remove_button unless @sibling
  end

  def render_thumbnail_button
    div(class: "top-left p-card") { button_to_set_thumb_img }
  end

  # A browser-native `observation[thumb_image_id]` radio group
  # submits the checked value directly, no Stimulus round-trip. A
  # static hidden default with the same name keeps the field cleared
  # when the thumb image is removed without picking another. See
  # `ObservationFormUpload#render_thumb_image_id_field`.
  #
  # The "pressed" state is CSS-only. No JS toggles `.active`. See
  # `_carousel.scss`.
  def button_to_set_thumb_img
    value = @img_instance&.id || "true"
    checked = @obs_thumb_id&.== @img_instance&.id

    render(Components::ApplicationForm::ButtonStyleRadio.new(
             name: "#{@record_param}[thumb_image_id]",
             value: value,
             id: "thumb_image_id_#{@img_id}",
             checked: checked,
             size: :sm, label_wrap: true,
             label: { class: "thumb_img_btn mr-3" }
           )) do
      span(class: "set_thumb_img_text") { :image_set_default.l }
      span(class: "is_thumb_img_text") { :image_add_default.l }
    end
  end

  def render_remove_button
    div(class: "top-right p-card") do
      remove_image_button(@img_instance&.id)
    end
  end

  def remove_image_button(image_id)
    action = image_id ? "removeAttachedItem" : "removeClickedItem"
    data = { "#{@upload_controller}-target": "removeImg",
             action: "#{@upload_controller}##{action}:prevent" }
    data[:image_id] = image_id if image_id

    render(Components::Form::ImageRemoveButton.new(
             class: class_names("remove_image_button fade",
                                Components::Collapsible::EXPANDED_CLASS),
             data: data
           ))
  end
end
