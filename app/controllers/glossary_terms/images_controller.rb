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
      return unless (upload = upload_image_args[:image])

      if upload.respond_to?(:original_filename)
        upload.original_filename.force_encoding("utf-8")
      end

      save_or_flash(Image.new(upload_image_args))
    end

    def upload_image_args
      {
        copyright_holder: @user.legal_name,
        when: Time.zone.now,
        license: @user.license,
        user: @user,
        image: image_upload_param
      }
    end

    # Test env needs the uploaded-file param permitted explicitly, since
    # Rack::Test's UploadedFile won't mass-assign through an unpermitted
    # ActionController::Parameters hash.
    def image_upload_param
      Rails.env.test? ? permit_upload_param : params.dig(:image, :upload)
    end

    def permit_upload_param
      params[:image]&.permit(:upload)&.dig(:upload)
    end

    def save_or_flash(image)
      if !image.save
        flash_object_errors(image)
        nil
      elsif !image.process_image
        name = image.original_name
        name = "???" if name.empty?
        flash_error(:runtime_image_invalid_image.t(name: name))
        flash_object_errors(image)
        nil
      else
        name = image.original_name
        name = "##{image.id}" if name.empty?
        flash_notice(:runtime_image_uploaded_image.t(name: name))
        image
      end
    end
  end
end
