# frozen_string_literal: true

module Images
  # `create` serves two distinct shapes, picked by whether
  # `params[:target_type]` is present:
  #
  # - Absent: builds an Image with no target yet -- temporarily
  #   unattached, pending attachment in a later request (the
  #   observation-create form's multi-image gallery, before the
  #   Observation itself exists) -- and responds JSON. Unchanged from
  #   before this controller grew the attach step below.
  # - Present: builds the Image AND attaches it to that target
  #   (GlossaryTerm/User/Project; see Images::Attachable), responding
  #   turbo_stream with that target's current-image(s) display. This
  #   is the turbo-upload flow's manual fetch target (see
  #   `turbo_upload_fields`/image-attachment_controller.js).
  class UploadsController < ApplicationController
    include Attachable

    before_action :login_required

    def create
      return create_and_attach if params[:target_type].present?

      create_unattached_image
    end

    private

    def create_unattached_image
      args = params[:image] || {}
      result = Image::Upload.create(image_attributes(args), url: args[:url])
      raise(result.image.formatted_errors.join("\n")) unless result.success?

      render_image(result.image, args)
    rescue StandardError => e
      render_errors(e.to_s, args)
    end

    ############################################################################
    # Build-and-attach: the turbo-upload flow.

    def create_and_attach
      return unless (@target = find_target!(params[:target_type],
                                            params[:target_id]))
      return unless check_target_permission?(params[:target_type])

      attach_staged_upload if staged_upload_param(params[:image] || {})
      render_current_image_turbo_stream
    end

    def attach_staged_upload
      image = upload_image(staged_upload_attributes)
      return unless image

      flash_attach_failure(params[:target_type]) unless
        attach_image_to_target?(image)
    end

    def flash_attach_failure(target_type)
      flash_error(:runtime_no_save.t(type: target_type.underscore.to_sym))
    end

    def staged_upload_attributes
      args = params[:image] || {}
      {
        user: @user,
        image: staged_upload_param(args),
        copyright_holder: args[:copyright_holder].to_s,
        when: Date.parse("#{args[:copyright_year]}0101"),
        license: License.safe_find(args[:license_id])
      }
    end

    # Test env needs the uploaded-file param permitted explicitly, since
    # Rack::Test's UploadedFile won't mass-assign through an unpermitted
    # ActionController::Parameters hash.
    def staged_upload_param(args)
      return args[:upload] unless Rails.env.test?

      params[:image]&.permit(:upload)&.dig(:upload)
    end

    def image_attributes(args)
      attrs = {
        created_at: Time.zone.now,
        user: @user,
        when: image_date(args),
        license_id: args[:license_id].to_i,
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
