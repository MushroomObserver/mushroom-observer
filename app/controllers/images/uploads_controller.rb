# frozen_string_literal: true

module Images
  class UploadsController < ApplicationController
    before_action :login_required

    # Uploads an image object without any other association yet (e.g.
    # the observation-create form's multi-image gallery, before the
    # Observation itself exists). Returns image as JSON object.
    # Because this is a POST, requires auth token
    def create
      args = params[:image] || {}
      result = ImageUpload.create(image_attributes(args), url: args[:url])
      raise(result.image.formatted_errors.join("\n")) unless result.success?

      render_image(result.image, args)
    rescue StandardError => e
      render_errors(e.to_s, args)
    end

    private

    def image_attributes(args)
      attrs = {
        created_at: Time.zone.now,
        user: @user,
        when: image_date(args),
        license_id: args[:license].to_i,
        notes: args[:notes].to_s,
        copyright_holder: args[:copyright_holder].to_s,
        original_name: image_original_name(args)
      }
      attrs[:image] = args[:upload] if args[:url].blank?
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

    def image_date(args)
      # TODO: handle invalid date
      hash = args[:when] || {}
      Date.new(hash["1i"].to_i,
               hash["2i"].to_i,
               hash["3i"].to_i)
    end
  end
end
