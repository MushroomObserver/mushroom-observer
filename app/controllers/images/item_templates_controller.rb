# frozen_string_literal: true

module Images
  # Per-item carousel-slide template, fetched once per newly-selected
  # file, before upload. See form-images/base_controller.js#
  # loadAndDisplayItem. Dispatched by `target_type`. Observation
  # renders its full slide with EXIF wiring; GlossaryTerm renders the
  # same slide/thumb pair without EXIF, under a different namespace.
  class ItemTemplatesController < ApplicationController
    include Attachable

    before_action :login_required
    layout false

    # Single belongs_to :image targets reach #new to stage a reuse
    # pick in place (see content-pane_controller.js), instead of the
    # carousel append the other branches render.
    SINGLE_SLOT_TARGETS = %w[User Project].freeze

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
      if SINGLE_SLOT_TARGETS.include?(params[:target_type])
        render_slot_stage
        return
      end

      @config = TARGET_CONFIG.fetch(params[:target_type],
                                    TARGET_CONFIG["Observation"])
      if reuse_image_ids.present?
        render(turbo_stream: reuse_templates)
      else
        render_blank_upload_preview
      end
    end

    private

    # Project/Profile's single image slot: stage a reuse pick by
    # turbo_stream-replacing the whole Slot (preview, fields, hidden
    # image_id) in place -- no attach, no redirect. Form-images--
    # reuse-panel#stage then closes the panel on success.
    def render_slot_stage
      return unless (@target = find_target!(params[:target_type],
                                            params[:target_id]))
      return unless check_target_permission?(params[:target_type])
      return head(:not_found) unless stage_image

      render(turbo_stream: slot_stage_stream)
    end

    # `image=`, not `image_id=` -- the latter only sets the FK column,
    # leaving the `:image` association's cache stale against it, which
    # raises under strict_loading the next time `slot_fragment` reads
    # `@target.image`. Captures the pre-pick image first, so
    # `slot_fragment` can offer a Reset button when this pick is
    # replacing an image that was already attached.
    def stage_image
      image = Image.safe_find(params[:image_id])
      return nil unless image

      old_image = @target.image
      @target.image = image
      @show_reset_link = @target.image_id_changed? && old_image.present?
      @target.image
    end

    def slot_stage_stream
      turbo_stream.replace(
        Components::Form::ImageAttachment::Manager.dom_id(@target),
        slot_fragment
      )
    end

    def slot_fragment
      case @target
      when ::User
        Views::Controllers::Images::ItemTemplates::SlotFragment.new(
          target: @target, user: @target, record_param: :user,
          preview_class: "profile-image-wrap mx-auto", centered: true,
          show_reset_link: @show_reset_link
        )
      when ::Project
        Views::Controllers::Images::ItemTemplates::SlotFragment.new(
          target: @target, user: @user, record_param: :project,
          preview_class: "banner-image-wrap banner-image-wrap-form mb-2",
          crop_hint: :form_projects_image_crop_hint.l,
          show_reset_link: @show_reset_link
        )
      end
    end

    # Checkboxed picks from the Reuse modal: one or more existing,
    # already-saved images, rendered as "good" so they get the same
    # EXIF/geocode and editable-field treatment a saved image already
    # gets (see the image-reuse plan for why).
    def reuse_image_ids
      Array(params[:image_ids]).map(&:to_s).compact_blank
    end

    def reuse_templates
      Image.where(id: reuse_image_ids).flat_map do |image|
        [append_item_template(image:, image_status: :good, reused: true),
         append_thumbnail_template(image:, image_status: :good,
                                   reused: true)]
      end
    end

    def render_blank_upload_preview
      @image = Image.new(user: @user, when: Time.zone.now,
                         copyright_holder: @user.legal_name)
      render(turbo_stream: [
               append_item_template(image: @image,
                                    img_id: params.permit(:img_id)[:img_id]),
               append_thumbnail_template(
                 image: @image, img_id: params.permit(:img_id)[:img_id]
               )
             ])
    end

    def append_item_template(image:, img_id: image.id.to_s,
                             image_status: :upload, reused: false)
      turbo_stream.append(
        "added_images",
        ::Components::Form::UploadGallery::TurboStreamSlide.new(
          user: @user, image:, img_id:,
          file_name: params.permit(:file_name)[:file_name],
          file_size: params.permit(:file_size)[:file_size],
          image_status:, reused:,
          record_param: @config[:record_param],
          upload_controller: @config[:upload_controller],
          exif_controller: @config[:exif_controller],
          year_only: @config[:year_only]
        )
      )
    end

    def append_thumbnail_template(image:, img_id: image.id.to_s,
                                  image_status: :upload, reused: false)
      turbo_stream.append(
        "added_thumbnails",
        ::Components::Form::UploadGallery::TurboStreamThumb.new(
          user: @user, image:, img_id:,
          carousel_id: @config[:carousel_id],
          upload_controller: @config[:upload_controller],
          image_status:, reused:
        )
      )
    end
  end
end
