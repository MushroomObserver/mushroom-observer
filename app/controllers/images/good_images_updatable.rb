# frozen_string_literal: true

module Images
  # Shared "good_image_ids" lifecycle: the full set of images a
  # record should end up attached to after Save. Already-attached
  # images on edit, plus newly selected uploads. Save reconciles
  # this via each including controller's attach_good_images, plus
  # the shared detach step below. Included by ObservationsController
  # and GlossaryTermsController.
  #
  # The including controller supplies:
  # - `good_images_target`: the record, @observation or @glossary_term
  # - `good_images_param_key`: its top-level params key
  module GoodImagesUpdatable
    extend ActiveSupport::Concern

    private

    # Images already uploaded or attached, not yet confirmed.
    # good_image_ids tracks them across requests; the upload
    # controller fills it in as each upload succeeds. Also stages
    # per-image field edits submitted in the good_image[<id>][...]
    # namespace, for persist_good_image_edits! to apply once the
    # parent record has saved.
    def update_good_images
      ids = params.dig(good_images_param_key, :good_image_ids) || ""
      @good_images = ids.split.filter_map { |id| Image.safe_find(id.to_i) }

      @good_images.each do |image|
        next unless permission?(image)

        args = params.dig(good_images_param_key, :good_image, image.id.to_s)
        next unless args

        stage_good_image_edit(image, args)
      end
    end

    # Ids picked via the Reuse modal, staged into good_image_ids
    # alongside the rest -- a subset of them, read so the including
    # controller's attach_good_images can log a reuse pick with
    # `log_reuse_for` instead of `log_create_for`.
    def reused_image_ids
      ids = params.dig(good_images_param_key, :reused_image_ids) || ""
      ids.split.to_set(&:to_i)
    end

    def stage_good_image_edit(image, args)
      image.current_user = @user
      image.attributes = args.permit(permitted_image_args)
      return unless good_image_edit_changed?(image)

      (@pending_good_image_edits ||= []) << image
    end

    def good_image_edit_changed?(image)
      image.when_changed? ||
        image.notes_changed? ||
        image.copyright_holder_changed? ||
        image.license_id_changed? ||
        image.original_name_changed?
    end

    # Call only after the parent record has saved.
    def persist_good_image_edits!
      (@pending_good_image_edits || []).each do |image|
        image.updated_at = Time.zone.now
        if image.save
          flash_notice(:runtime_image_updated_notes.t(id: image.id))
        else
          flash_object_errors(image)
        end
      end
    end

    # Detaches anything currently attached but missing from the
    # submitted good_image_ids. Reads good_image_ids from params
    # directly, not @good_images, since Observation calls this
    # before update_good_images sets @good_images.
    def detach_removed_images
      new_ids = params.dig(good_images_param_key, :good_image_ids)&.split ||
                []
      good_images_target.images.each do |image|
        next if new_ids.include?(image.id.to_s)

        detach_removed_image(image)
      end
    end

    def detach_removed_image(image)
      unless good_images_target.remove_image(image)
        flash_error(:glossary_error_description_or_image.t)
        return
      end

      image.current_user = @user
      image.log_remove_from(good_images_target)
      flash_notice(:runtime_image_remove_success.t(id: image.id))
    end
  end
end
