# frozen_string_literal: true

module Images
  # Per-item carousel-slide template, fetched once per newly-selected
  # file (before it's uploaded) by every form-images family controller
  # (see app/javascript/controllers/form-images/base_controller.js#
  # loadAndDisplayItem). Dispatched by `target_type` -- Observation's
  # request renders its full carousel slide (with EXIF wiring);
  # GlossaryTerm's renders the same slide/thumb pair, minus EXIF, under
  # a different params namespace and carousel.
  class ItemTemplatesController < ApplicationController
    before_action :login_required
    layout false

    TARGET_CONFIG = {
      "Observation" => {
        carousel_id: "observation_upload_images_carousel",
        record_param: "observation",
        upload_controller: "form-images--observation",
        exif_controller: "form-images--exif",
        year_only: false
      },
      "GlossaryTerm" => {
        carousel_id: "glossary_term_upload_images_carousel",
        record_param: "glossary_term",
        upload_controller: "form-images--glossary-term",
        exif_controller: nil,
        year_only: true
      }
    }.freeze

    def new
      @config = TARGET_CONFIG.fetch(params[:target_type],
                                    TARGET_CONFIG["Observation"])
      @image = Image.new(user: @user, when: Time.zone.now,
                         copyright_holder: @user.legal_name)
      render(turbo_stream: [
               prepend_item_template, prepend_thumbnail_template
             ])
    end

    private

    def prepend_item_template
      turbo_stream.prepend(
        "added_images",
        ::Components::Form::UploadGallery::TurboStreamSlide.new(
          user: @user, image: @image,
          img_id: params.permit(:img_id)[:img_id],
          file_name: params.permit(:file_name)[:file_name],
          file_size: params.permit(:file_size)[:file_size],
          record_param: @config[:record_param],
          upload_controller: @config[:upload_controller],
          exif_controller: @config[:exif_controller],
          year_only: @config[:year_only]
        )
      )
    end

    def prepend_thumbnail_template
      turbo_stream.prepend(
        "added_thumbnails",
        ::Components::Form::UploadGallery::TurboStreamThumb.new(
          user: @user, image: @image,
          img_id: params.permit(:img_id)[:img_id],
          carousel_id: @config[:carousel_id],
          upload_controller: @config[:upload_controller]
        )
      )
    end
  end
end
