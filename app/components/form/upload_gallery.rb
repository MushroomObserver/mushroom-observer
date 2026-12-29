# frozen_string_literal: true

# Editable image-upload carousel -- shared by Observation's form and
# GlossaryTerm's. Wraps the `Components::Carousel` primitive in
# form-specific chrome (Stimulus targets for the upload-handling and,
# when present, EXIF-handling controller; a wrapped controls strip; and
# `d-none` toggle on the indicator list when there's only one image) and
# registers per-image slides + thumbnails via the carousel's
# `c.item(...) { … }` / `c.thumb(...) { … }` API.
#
# @example
#   render Components::Form::UploadGallery.new(
#     user: @user,
#     images: @good_images,
#     obs_thumb_id: @observation.thumb_image_id,
#     exif_data: @exif_data
#   )
class Components::Form::UploadGallery < Components::Base
  prop :images, _Nilable(_Array(::Image)), default: nil
  prop :sibling_images, _Array(::Image), default: -> { [] }
  prop :user, _Nilable(::User)
  prop :carousel_id, ::String,
       default: "observation_upload_images_carousel"
  prop :obs_thumb_id, _Nilable(::Integer), default: nil
  # `{ image_id => exif_hash }`. Inner hash is camera/EXIF metadata
  # (strings / nils); validated as a plain Hash so callers aren't
  # locked into a specific key/value shape.
  prop :exif_data, _Hash(::Integer, ::Hash), default: -> { {} }
  # The owning record's top-level params key -- threaded through to
  # FieldProxy (per-image fields, thumb radio name) so this gallery can
  # serve more than Observation.
  prop :record_param, ::String, default: "observation"
  # Stimulus identifiers for the upload-handling and EXIF-handling
  # controllers wired onto each slide/thumbnail. `exif_controller: nil`
  # omits the EXIF data attributes/action -- GlossaryTerm has no EXIF
  # wiring, unlike Observation.
  prop :upload_controller, ::String, default: "form-images--observation"
  prop :exif_controller, _Nilable(::String), default: "form-images--exif"
  # GlossaryTerm's date is a copyright year, not a capture date --
  # see Components::Form::ImageFields's `year_only:`.
  prop :year_only, _Boolean, default: false

  def view_template
    Carousel(
      carousel_id: @carousel_id,
      wrapper_class: "image-form-carousel",
      inner_id: "added_images",
      indicators_id: "added_thumbnails",
      indicators_class_extra: indicators_d_none,
      controls_wrap_class: "carousel-control-wrap",
      extra_data: carousel_wrapper_data
    ) do |c|
      register_slides(c)
      register_thumbnails(c)
    end
  end

  private

  def carousel_wrapper_data
    data = { "#{@upload_controller}-target": "carousel" }
    data[:"#{@exif_controller}-target"] = "carousel" if @exif_controller
    data
  end

  def total_image_count
    (@images&.length || 0) + @sibling_images.length
  end

  def indicators_d_none
    total_image_count <= 1 ? "d-none" : ""
  end

  def register_slides(carousel)
    register_upload_slides(carousel)
    register_sibling_slides(carousel)
  end

  def register_upload_slides(carousel)
    @images&.each do |image|
      register_upload_slide(carousel, image)
    end
  end

  def register_upload_slide(carousel, image)
    img_id_for_dom = image&.id || "img_id_missing"
    upload = image&.created_at.nil?
    carousel.item(id: "carousel_item_#{img_id_for_dom}",
                  class: "carousel-item",
                  data: upload_slide_data(image, upload)) do
      render(Components::Form::UploadGallery::Item.new(
               user: @user,
               image: image,
               upload: upload,
               obs_thumb_id: @obs_thumb_id,
               camera_info: @exif_data[image&.id] || {},
               record_param: @record_param,
               upload_controller: @upload_controller,
               exif_controller: @exif_controller,
               year_only: @year_only
             ))
    end
  end

  # Matches the legacy `data: { … geocode: @camera_info.to_json unless
  # @upload }` pattern: geocode only emitted for non-upload slides; an
  # `{}` exif hash still serializes to "{}". Both are skipped when this
  # gallery has no EXIF wiring.
  def upload_slide_data(image, upload)
    img_id_for_dom = image&.id || "img_id_missing"
    status = upload ? "upload" : "good"
    data = item_target_data(img_id_for_dom, status)
    data[:geocode] = (@exif_data[image&.id] || {}).to_json if
      @exif_controller && !upload
    data
  end

  def item_target_data(img_id_for_dom, status)
    data = {
      "#{@upload_controller}-target": "item",
      image_uuid: img_id_for_dom,
      image_status: status
    }
    if @exif_controller
      data[:"#{@exif_controller}-target"] = "item"
      data[:action] = "#{@exif_controller}:populated->#{@upload_controller}" \
                      "#itemExifPopulated"
    end
    data
  end

  def register_sibling_slides(carousel)
    @sibling_images.each do |image|
      register_sibling_slide(carousel, image)
    end
  end

  def register_sibling_slide(carousel, image)
    img_id_for_dom = image&.id || "img_id_missing"
    carousel.item(id: "carousel_item_#{img_id_for_dom}",
                  class: "carousel-item",
                  data: sibling_slide_data(image)) do
      render(Components::Form::UploadGallery::Item.new(
               user: @user,
               image: image,
               upload: false,
               obs_thumb_id: @obs_thumb_id,
               camera_info: @exif_data[image&.id] || {},
               sibling: true,
               record_param: @record_param,
               upload_controller: @upload_controller,
               exif_controller: @exif_controller,
               year_only: @year_only
             ))
    end
  end

  # `image_status: "good"` -- sibling slides are pre-existing images
  # from another observation, not editable here. The upload
  # controller's `itemTargetConnected` returns early on "good"/"upload";
  # anything else logs an error and skips. Sibling-specific UI is gated
  # by the `sibling: true` prop, not the status string.
  #
  # geocode carries the image's EXIF location (empty when it has
  # none, so "Use this info" leaves the coords alone); exif_date
  # carries the reflection's date for the same button to adopt. Both
  # are sibling/EXIF concepts that only apply with EXIF wiring.
  def sibling_slide_data(image)
    img_id_for_dom = image&.id || "img_id_missing"
    data = item_target_data(img_id_for_dom, "good")
    return data unless @exif_controller

    data[:geocode] = sibling_geocode(image)
    data[:exif_date] = sibling_exif_date(image)
    data
  end

  # Only the image's EXIF location, and only when present -- an empty
  # string tells the EXIF controller to leave the observation's
  # coordinates alone.
  def sibling_geocode(image)
    info = @exif_data[image&.id] || {}
    return "" if info[:lat].blank? || info[:lng].blank?

    { lat: info[:lat], lng: info[:lng], alt: info[:alt] }.to_json
  end

  # The reflection's date as the SimpleDate the EXIF controller
  # transfers onto the observation.
  def sibling_exif_date(image)
    SimpleDate.from_date(image&.when)&.to_json
  end

  def register_thumbnails(carousel)
    register_upload_thumbnails(carousel)
    register_sibling_thumbnails(carousel)
  end

  def register_upload_thumbnails(carousel)
    @images&.each do |image|
      register_thumbnail(carousel, image, status: thumb_status(image))
    end
  end

  def register_sibling_thumbnails(carousel)
    @sibling_images.each do |image|
      register_thumbnail(carousel, image, status: "good")
    end
  end

  def register_thumbnail(carousel, image, status:)
    img_id_for_dom = image&.id || "img_id_missing"
    carousel.thumb(id: "carousel_thumbnail_#{img_id_for_dom}",
                   data: { "#{@upload_controller}-target": "thumbnail",
                           image_uuid: img_id_for_dom,
                           image_status: status }) do
      render(Components::ImageGallery::Thumbnail.new(
               user: @user, image: image, upload: image&.created_at.nil?
             ))
    end
  end

  def thumb_status(image)
    image&.created_at.nil? ? "upload" : "good"
  end
end
