# frozen_string_literal: true

module Images
  # Shared "good_image_ids" lifecycle -- the full set of images a
  # record should end up attached to after Save: already-attached
  # images on edit, plus any newly selected uploads, reconciled by
  # Save into both an attach step (per-controller -- see
  # attach_good_images on each including controller) and the shared
  # detach step below. Included by ObservationsController and
  # GlossaryTermsController.
  #
  # The including controller supplies:
  # - `good_images_target` -- the record (@observation/@glossary_term)
  # - `good_images_param_key` -- its top-level params key (:observation/
  #   :glossary_term)
  module GoodImagesUpdatable
    extend ActiveSupport::Concern

    private

    # List of images already uploaded (or already attached, on edit)
    # but not yet confirmed -- tracked across requests by
    # good_image_ids, a hidden field the upload controller fills in
    # as each upload succeeds. Also applies any per-image field edits
    # submitted alongside it (Form::UploadGallery::Fields'
    # good_image[<id>][...] namespace).
    def update_good_images
      ids = params.dig(good_images_param_key, :good_image_ids) || ""
      @good_images = ids.split.filter_map { |id| Image.safe_find(id.to_i) }

      @good_images.each do |image|
        next unless permission?(image)

        args = params.dig(good_images_param_key, :good_image, image.id.to_s)
        next unless args

        update_good_image_edit(image, args)
      end
    end

    def update_good_image_edit(image, args)
      image.current_user = @user
      image.attributes = args.permit(permitted_image_args)
      return unless good_image_edit_changed?(image)

      save_good_image_edit(image)
    end

    def good_image_edit_changed?(image)
      image.when_changed? ||
        image.notes_changed? ||
        image.copyright_holder_changed? ||
        image.license_id_changed? ||
        image.original_name_changed?
    end

    def save_good_image_edit(image)
      image.updated_at = Time.zone.now
      if image.save
        flash_notice(:runtime_image_updated_notes.t(id: image.id))
      else
        flash_object_errors(image)
      end
    end

    # Anything currently attached but missing from the submitted
    # good_image_ids has been removed in the carousel, so detach it.
    # Reads good_image_ids straight from params, not @good_images --
    # Observation calls this before update_good_images sets
    # @good_images, so this stands independent of that call order.
    def detach_removed_images
      new_ids = params.dig(good_images_param_key, :good_image_ids)&.split ||
                []
      good_images_target.images.each do |image|
        next if new_ids.include?(image.id.to_s)

        detach_removed_image(image)
      end
    end

    def detach_removed_image(image)
      good_images_target.remove_image(image)
      image.current_user = @user
      image.log_remove_from(good_images_target)
      flash_notice(:runtime_image_remove_success.t(id: image.id))
    end
  end
end
