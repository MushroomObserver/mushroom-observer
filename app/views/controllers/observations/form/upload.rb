# frozen_string_literal: true

# Upload section of the observation form. Renders the add-image row
# and hidden fields for image management. Sub-component of
# `Views::Controllers::Observations::Form`.
#
# @param form [Components::ApplicationForm] the parent form
# @param good_images [Array<Image>] already uploaded images
class Views::Controllers::Observations::Form::Upload < Views::Base
  prop :form, ::Components::ApplicationForm
  prop :good_images, _Array(::Image), default: -> { [] }
  prop :observation, ::Observation

  def view_template
    render(Components::Form::ImageAddUI.new(
             target: @observation, upload_controller: "form-images--observation"
           ))
    DropPasteHint(wrap_class: "d-block mt-1")
    render_good_image_ids_field
    render_reused_image_ids_field
    render_thumb_image_id_field
  end

  private

  def render_good_image_ids_field
    # Nested under observation[] for Superform param consistency
    input(
      type: "hidden",
      name: "observation[good_image_ids]",
      value: @good_images.map(&:id).join(" "),
      data: { "form-images--observation-target" => "goodImageIds" }
    )
  end

  # Ids staged via the Reuse modal -- a subset of good_image_ids, so
  # the controller can log a reuse pick as reused rather than created.
  def render_reused_image_ids_field
    input(
      type: "hidden",
      name: "observation[reused_image_ids]",
      value: "",
      data: { "form-images--observation-target" => "reusedImageIds" }
    )
  end

  # Static hidden sidecar for `observation[thumb_image_id]`. Ensures
  # the param is *always* submitted (defaulting to ""), so removing
  # the currently-selected thumb image without picking another one
  # clears the model field rather than retaining a now-deleted image
  # id. The actual thumb selection is the checked radio in
  # `Form::UploadGallery::Item#button_to_set_thumb_img`; the radios share the
  # same `name`, are posted AFTER this hidden in form order, and the
  # checked one's value wins in Rails' param parsing.
  def render_thumb_image_id_field
    input(type: "hidden", name: "observation[thumb_image_id]",
          value: "", autocomplete: "off")
  end
end
