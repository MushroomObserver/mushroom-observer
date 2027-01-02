# frozen_string_literal: true

module Images
  # Build-or-find the Image a record's single-image slot wants
  # attached. A freshly uploaded file, `record_param[image][file]`,
  # takes priority over `record_param[image_id]`: the current image
  # by default, a reuse pick, or blank for no image. Included by
  # ProjectsController, its Creation module, and
  # Account::ProfileController, each with a distinct attach step
  # since the association shape differs per model.
  module Uploadable
    extend ActiveSupport::Concern

    private

    # `record_param` is the owning model's top-level params key (e.g.
    # :project, :glossary_term). Memoized so the attach step and a
    # failed-submission reload (which carries the id forward) share
    # one build. `current_image:` is what a stale/tampered nonblank
    # image_id falls back to -- only an explicit blank id means
    # "remove the image," so an id that no longer resolves must not
    # be treated the same way. Callers with no existing image to fall
    # back to (a brand-new record) can omit it.
    def new_attached_image(record_param, current_image: nil)
      return @new_attached_image if defined?(@new_attached_image)

      @new_attached_image = build_or_find_new_attached_image(
        record_param, current_image: current_image
      )
    end

    def build_or_find_new_attached_image(record_param, current_image: nil)
      args = params[record_param][:image] || {}
      if args[:file].blank?
        return find_existing_new_attached_image(
          record_param, args, current_image: current_image
        )
      end

      upload_new_attached_image(record_param, args,
                                current_image: current_image)
    end

    def upload_new_attached_image(record_param, args, current_image: nil)
      result = Image::Upload.create(
        Image::Upload.attributes_from_copyright_params(args, user: @user)
      )
      return result.image if result.success?

      flash_object_errors(result.image)
      # A failed replacement upload must not clear whatever image_id the
      # slot already carried -- only a submitted blank image_id means
      # "remove the image."
      resolve_submitted_image_id(record_param, current_image)
    end

    # Applies submitted metadata to a reused/already-attached image
    # only when the current user has permission on it -- reusing
    # someone else's image must not rewrite their copyright/license/
    # notes. Warns rather than silently discarding the edit when
    # permission is denied.
    def find_existing_new_attached_image(record_param, args, current_image: nil)
      image_id = params[record_param][:image_id].presence
      return nil unless image_id

      image = Image.safe_find(image_id)
      if image
        apply_or_warn_about_copyright_params(image, args)
        return image
      end

      # The submitted id didn't resolve -- fall back to current_image
      # without touching it: these copyright/date/license/notes params
      # were submitted for the unresolved id, not for whatever's
      # already attached.
      flash_warning(:runtime_image_reuse_invalid_id.t(id: image_id))
      current_image
    end

    # A nonblank image_id that no longer resolves (deleted concurrently,
    # or tampered with) must not be read as the explicit-blank "remove
    # the image" signal -- fall back to whatever was already attached
    # instead of silently detaching it.
    def resolve_submitted_image_id(record_param, current_image)
      image_id = params[record_param][:image_id].presence
      return current_image unless image_id

      image = Image.safe_find(image_id)
      return image if image

      flash_warning(:runtime_image_reuse_invalid_id.t(id: image_id))
      current_image
    end

    # Doesn't persist yet -- only stages the edit, in
    # @pending_image_copyright_edit, for persist_image_copyright_edit!
    # to apply once the parent record has saved. A reused image's
    # copyright fields must not change when the parent's save fails.
    def apply_or_warn_about_copyright_params(image, args)
      return if args.blank?
      return flash_warning(:runtime_image_reuse_metadata_not_editable.t) unless
        permission?(image)

      @pending_image_copyright_edit =
        [image, copyright_attributes_from_params(args)]
    end

    def copyright_attributes_from_params(args)
      {
        copyright_holder: args[:copyright_holder].to_s,
        when: Image::Upload.date_from_params(args),
        license: Image::Upload.resolved_license(args, user: @user),
        notes: args[:notes].to_s,
        original_name: args[:original_name].to_s
      }
    end

    # Call only after the parent record has saved.
    def persist_image_copyright_edit!
      return unless @pending_image_copyright_edit

      image, attrs = @pending_image_copyright_edit
      # Image#track_copyright_changes (an after_update callback) logs
      # a CopyrightChange attributed to current_user when any of
      # these fields change -- CopyrightChange requires a user, so a
      # nil current_user fails that record's validation and Rails
      # silently turns the whole update into a false/no-op.
      image.current_user = @user
      flash_object_errors(image) unless image.update(attrs)
    end
  end
end
