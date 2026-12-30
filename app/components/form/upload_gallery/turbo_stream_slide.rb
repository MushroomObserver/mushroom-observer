# frozen_string_literal: true

# Single-slide wrapper for the upload turbo_stream path. When the user
# adds an image, `Images::ItemTemplatesController#new` (see that
# controller) turbo_stream-prepends a slide to `#added_images` and a
# thumbnail to `#added_thumbnails`. In the gallery's `view_template`,
# the slide's `<div class="item carousel-item active" data-…>` wrapper
# is emitted by the shared `Components::Carousel` primitive's
# `c.item(...)`; from a turbo_stream there's no primitive context, so
# this thin component reproduces the same wrapper-shape around
# `UploadGallery::Item`.
class Components::Form::UploadGallery::TurboStreamSlide < Components::Base
  prop :user, _Nilable(::User), default: nil
  prop :image, _Nilable(::Image), default: nil
  prop :img_id, ::String
  prop :file_name, _Nilable(::String), default: nil
  prop :file_size, _Nilable(::String), default: nil
  prop :image_status, _Union(:upload, :good), default: :upload
  prop :reused, _Boolean, default: false
  prop :record_param, ::String, default: "observation"
  prop :upload_controller, ::String, default: "form-images--observation"
  prop :exif_controller, _Nilable(::String), default: "form-images--exif"
  prop :year_only, _Boolean, default: false

  def view_template
    div(id: "carousel_item_#{@img_id}",
        class: "item carousel-item active",
        data: item_data) do
      render(Components::Form::UploadGallery::Item.new(
               user: @user,
               image: @image,
               img_id: @img_id,
               upload: @image_status == :upload,
               obs_thumb_id: nil,
               camera_info: camera_info,
               record_param: @record_param,
               upload_controller: @upload_controller,
               exif_controller: @exif_controller,
               year_only: @year_only
             ))
    end
  end

  private

  # A reuse pick has no local file to preview, so camera_info only
  # needs what the carousel's "good_image" path already shows --
  # date and original filename. GPS loads separately via
  # Components::Form::CameraInfo's lazy EXIFGeocodeJob frame, keyed
  # off `upload: false`, not off anything passed here.
  def camera_info
    return { file_name: @file_name, file_size: @file_size } if
      @image_status == :upload

    { date: @image&.when&.strftime("%d-%B-%Y"),
      file_name: @image&.original_name }
  end

  def item_data
    data = {
      "#{@upload_controller}-target": "item",
      image_uuid: @img_id,
      image_status: @image_status.to_s,
      reused: @reused.to_s
    }
    if @exif_controller
      data[:"#{@exif_controller}-target"] = "item"
      data[:action] = "#{@exif_controller}:populated->#{@upload_controller}" \
                      "#itemExifPopulated"
    end
    data
  end
end
