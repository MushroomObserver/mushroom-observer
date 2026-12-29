# frozen_string_literal: true

module Images
  # Build-or-find the Image a record's single-image slot
  # (`record_param[image_id]`) wants attached: a freshly uploaded
  # file takes priority (`record_param[image][file]`), else the id
  # itself -- the current image by default, a reuse pick, or blank
  # (no image). Included by ProjectsController, its Creation module,
  # and Account::ProfileController, each with a distinct attach step
  # (the association shape differs per model).
  module Uploadable
    extend ActiveSupport::Concern

    private

    # `record_param` is the owning model's top-level params key (e.g.
    # :project, :glossary_term). Memoized so the attach step and a
    # failed-submission reload (which carries the id forward) share
    # one build.
    def new_attached_image(record_param)
      return @new_attached_image if defined?(@new_attached_image)

      @new_attached_image = build_or_find_new_attached_image(record_param)
    end

    def build_or_find_new_attached_image(record_param)
      args = params[record_param][:image] || {}
      return find_existing_new_attached_image(record_param, args) if
        args[:file].blank?

      result = Image::Upload.create(
        Image::Upload.attributes_from_copyright_params(args, user: @user)
      )
      flash_object_errors(result.image) unless result.success?
      result.success? ? result.image : nil
    end

    # Applies submitted metadata to a reused/already-attached image
    # only when the current user has permission on it -- reusing
    # someone else's image must not rewrite their copyright/license/
    # notes. Warns rather than silently discarding the edit when
    # permission is denied.
    def find_existing_new_attached_image(record_param, args)
      image_id = params[record_param][:image_id].presence
      return nil unless image_id

      image = Image.safe_find(image_id)
      apply_or_warn_about_copyright_params(image, args) if image
      image
    end

    def apply_or_warn_about_copyright_params(image, args)
      return if args.blank?
      return flash_warning(:runtime_image_reuse_metadata_not_editable.t) unless
        permission?(image)

      apply_submitted_copyright_params(image, args)
    end

    def apply_submitted_copyright_params(image, args)
      return if args.blank?

      # Image#track_copyright_changes (an after_update callback) logs
      # a CopyrightChange attributed to current_user when any of
      # these fields change -- CopyrightChange requires a user, so a
      # nil current_user fails that record's validation and Rails
      # silently turns the whole update into a false/no-op.
      image.current_user = @user
      success = image.update(
        copyright_holder: args[:copyright_holder].to_s,
        when: Image::Upload.date_from_params(args),
        license: Image::Upload.resolved_license(args, user: @user),
        notes: args[:notes].to_s,
        original_name: args[:original_name].to_s
      )
      flash_object_errors(image) unless success
    end
  end
end
