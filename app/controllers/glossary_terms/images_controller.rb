# frozen_string_literal: true

module GlossaryTerms
  class ImagesController < ApplicationController
    before_action :login_required

    # Uploads a new image and attaches it to the term, from the Edit
    # page's gallery (glossary-term-images_controller.js fetch).
    def create
      return unless (@object = find_or_goto_index(
        GlossaryTerm, params[:glossary_term_id].to_s
      ))

      if (image = process_upload)
        @object.add_image(image)
        @object.save
      end
      render_gallery_turbo_stream
    end

    # Detaches one image from the term (not destroy!).
    def destroy
      return unless (@object = find_or_goto_index(
        GlossaryTerm, params[:glossary_term_id].to_s
      ))

      if (image = Image.safe_find(params[:id])) && @object.images.member?(image)
        @object.remove_image(image)
        image.current_user = @user
        image.log_remove_from(@object)
        flash_notice(:runtime_image_remove_success.t(id: image.id))
      end
      render_gallery_turbo_stream
    end

    private

    def render_gallery_turbo_stream
      render(turbo_stream: [
               turbo_stream.replace(
                 Views::Controllers::GlossaryTerms::Images::Gallery::GALLERY_ID,
                 Views::Controllers::GlossaryTerms::Images::Gallery.new(
                   term: @object
                 )
               ),
               turbo_stream_flash_update
             ])
    end

    def process_upload
      return unless (upload = image_upload_param)

      if upload.respond_to?(:original_filename)
        upload.original_filename.force_encoding("utf-8")
      end

      upload_image(
        copyright_holder: image_params[:copyright_holder],
        when: Date.parse("#{image_params[:copyright_year]}0101"),
        license: License.safe_find(image_params[:license_id]),
        user: @user,
        image: upload
      )
    end

    def image_params
      params[:image] || {}
    end

    # Test env needs the uploaded-file param permitted explicitly, since
    # Rack::Test's UploadedFile won't mass-assign through an unpermitted
    # ActionController::Parameters hash.
    def image_upload_param
      Rails.env.test? ? permit_upload_param : image_params[:upload]
    end

    def permit_upload_param
      params[:image]&.permit(:upload)&.dig(:upload)
    end
  end
end
