# frozen_string_literal: true

module Images
  # Builds a standalone Image from a raw file upload, with no target
  # yet -- every record that uploads an image (Observation's
  # multi-image carousel, GlossaryTerm's good_image_ids flow,
  # Project/Profile's single-image slot) attaches it as part of its
  # own form submission instead of here. Responds JSON.
  class UploadsController < ApplicationController
    before_action :login_required

    def create
      args = params[:image] || {}
      result = Image::Upload.create(image_attributes(args), url: args[:url])
      raise(result.image.formatted_errors.join("\n")) unless result.success?

      render_image(result.image, args)
    rescue StandardError => e
      render_errors(e.to_s, args)
    end

    private

    def image_attributes(args)
      attrs = Image::Upload.attributes_from_copyright_params(args, user: @user)
      attrs[:created_at] = Time.zone.now
      attrs[:original_name] = image_original_name(args)
      attrs.delete(:file) if args[:url].present?
      attrs
    end

    def render_image(image, _args)
      # No per-upload success flash: uploads now run concurrently (#5238),
      # and MO's session-based flash loses writes under parallel requests.
      # The created observation page already shows the uploaded images, so
      # the per-image confirmation was redundant.
      render(json: image)
    end

    def render_errors(errors, args)
      name = args[:original_name].to_s
      errors += "\n#{:runtime_no_upload_image.t(name: name)}"
      logger.error("UPLOAD_FAILED: #{errors.inspect}")
      render(plain: errors.strip_html, status: :internal_server_error)
    end

    def image_original_name(args)
      return nil if @user.keep_filenames == "toss"

      args[:original_name].to_s
    end
  end
end
