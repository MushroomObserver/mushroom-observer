# frozen_string_literal: true

module Observations::Images
  class UploadsController < ApplicationController
    before_action :login_required

    layout false

    # This action returns formatted HTML (upload image template) for one image
    # to the Stimulus form-images_controller. This is added to the page
    # when uploading multiple images on create observation. Returns two
    # turbo_stream actions: prepend a `Form::UploadGallery::TurboStreamSlide`
    # to `#added_images` and a `Form::UploadGallery::TurboStreamThumb` to
    # `#added_thumbnails`. (The wrapper components reproduce the
    # `<div class="item">` / `<li class="carousel-indicator">` shapes that
    # `Components::Carousel`'s `c.item(...)` / `c.thumb(...)` registration
    # owns inline -- needed for the turbo_stream insertion path because
    # there's no primitive context there.)
    def new
      @licenses = License.available_names_and_ids(@user.license)
      @image = Image.new(user: @user, when: Time.zone.now,
                         copyright_holder: @user.legal_name)
      render(turbo_stream: [
               prepend_form_carousel_item, prepend_carousel_thumbnail
             ])
    end

    private

    def prepend_form_carousel_item
      turbo_stream.prepend(
        "added_images",
        ::Components::Form::UploadGallery::TurboStreamSlide.new(
          user: @user, image: @image,
          img_id: params.permit(:img_id)[:img_id],
          file_name: params.permit(:file_name)[:file_name],
          file_size: params.permit(:file_size)[:file_size]
        )
      )
    end

    def prepend_carousel_thumbnail
      turbo_stream.prepend(
        "added_thumbnails",
        ::Components::Form::UploadGallery::TurboStreamThumb.new(
          user: @user, image: @image,
          img_id: params.permit(:img_id)[:img_id]
        )
      )
    end
  end
end
