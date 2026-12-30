# frozen_string_literal: true

# Single-thumbnail wrapper for the upload turbo_stream path —
# sibling of `Components::Form::UploadGallery::TurboStreamSlide`.
# Emits the `<li class="carousel-indicator">` wrapper around an
# `ImageGallery::Thumbnail` so the turbo_stream prepend lands
# correctly inside `#added_thumbnails`.
class Components::Form::UploadGallery::TurboStreamThumb < Components::Base
  prop :user, _Nilable(::User), default: nil
  prop :image, _Nilable(::Image), default: nil
  prop :img_id, ::String
  prop :carousel_id, ::String,
       default: "observation_upload_images_carousel"
  prop :upload_controller, ::String, default: "form-images--observation"
  prop :image_status, _Union(:upload, :good), default: :upload
  prop :reused, _Boolean, default: false

  def view_template
    li(id: "carousel_thumbnail_#{@img_id}",
       class: "carousel-indicator mx-1",
       data: {
         target: "##{@carousel_id}",
         slide_to: "0",
         "#{@upload_controller}-target": "thumbnail",
         image_uuid: @img_id,
         image_status: @image_status.to_s,
         reused: @reused.to_s
       }) do
      render(Components::ImageGallery::Thumbnail.new(
               user: @user, image: @image, upload: @image_status == :upload
             ))
    end
  end
end
