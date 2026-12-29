# frozen_string_literal: true

# Current (or staged) image plus Remove/Reset, both hidden when
# there's no image. Remove/Reset render as absolutely-positioned
# top-left/top-right overlays on the outer wrap rather than inside
# preview_class's box, so they aren't clipped to it when preview_class
# is narrower than the panel (e.g. profile's max-width).
# image-attachment_controller.js swaps the `<img>` src for a new
# file's local preview and toggles Remove; nothing here saves.
class Components::Form::ImageAttachment::Image < Components::Base
  include Phlex::Slotable

  prop :image, _Nilable(::Image)
  prop :preview_class, String
  prop :crop_hint, _Nilable(String), default: nil

  slot :reset_button

  def view_template
    div(class: "position-relative") do
      render_empty_message
      render_preview
      render_overlay_buttons
    end
    render_crop_hint
  end

  private

  def render_crop_hint
    return unless @crop_hint

    Help(content: @crop_hint, class: "image-crop-hint d-block mt-1")
  end

  # Rendered before preview_class's box, not inside it, so the
  # message isn't width-limited to that box.
  def render_empty_message
    p(class: class_names("mb-2", ("d-none" if @image)),
      data: { image_attachment_target: "emptyMessage" }) do
      plain(:project_current_image_none.l)
    end
  end

  def render_preview
    div(class: @preview_class) do
      img(src: @image&.large_url, class: image_class,
          data: { image_attachment_target: "previewImg" })
    end
  end

  def render_overlay_buttons
    div(class: ("d-none" if @image.nil?),
        data: { image_attachment_target: "removeWrapper" }) do
      div(class: "top-left p-card") { render(reset_button_slot) } if
        reset_button_slot?
      div(class: "top-right p-card") { render_remove_button }
    end
  end

  def image_class
    class_names("object-fit-cover", ("d-none" if @image.nil?))
  end

  def render_remove_button
    Button(
      size: :sm,
      name: :image_remove_remove.l,
      icon: :remove,
      icon_class: "text-danger",
      icon_position: :after,
      show_label: :always,
      data: { action: "image-attachment#remove" }
    )
  end
end
