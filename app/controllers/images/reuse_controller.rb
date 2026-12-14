# frozen_string_literal: true

# Shared "attach/detach an existing image" index, serving the
# observation / glossary_term / profile / project pages.
# `params[:target_type]`/`params[:target_id]` (query params on every
# request -- see config/routes.rb) pick the target; see
# `Images::Attachable::TARGET_MODELS`. `index` is an index with
# interactions, same shape as `Observations::IdentifyController` --
# the generic `build_index_with_query` machinery supplies the Image
# query/pagination. `update` is a RESTful member action on the image
# itself (`POST /images/:id/reuse`) that attaches `params[:id]`'s
# Image to the target; `destroy` (`DELETE /images/:id/attachment`)
# detaches it -- the inverse of the same relationship, regardless of
# whether the image got there via reuse or a fresh upload. `destroy`
# is reached from the async staged-upload gallery's remove button
# (image-attachment_controller.js), so it responds turbo_stream for
# every target but Observation (see Attachable's shared
# `render_current_image_turbo_stream`).
module Images
  class ReuseController < ApplicationController
    include Attachable

    before_action :login_required

    def index
      return unless (@target = find_target!(params[:target_type],
                                            params[:target_id]))
      return unless check_target_permission?(params[:target_type])
      return redirect_reflection_to_companion if reflection_target?

      force_index_filter_params
      build_index_with_query
    end

    # Per-thumbnail links and the id-entry form POST here.
    def update
      return unless (@target = find_target!(params[:target_type],
                                            params[:target_id]))
      return unless check_target_permission?(params[:target_type])
      return unless (@target = attach_target)

      image = Image.safe_find(params[:id])
      return render_invalid_image_id unless image

      attach_image_to_target_type(image)
    end

    def destroy
      return unless (@target = find_target!(params[:target_type],
                                            params[:target_id]))
      return unless check_target_permission?(params[:target_type])

      image = Image.safe_find(params[:id])
      return render_invalid_image_id unless image

      flash_detach_success(image) if detach_image_from_target?(image)
      respond_to_detach
    end

    def controller_model_name
      "Image"
    end

    private

    # `always_index: true` must win over whatever
    # `create_query_from_url_params` itself returns (it only forces
    # this on `?always_index=1`) -- a single reusable image must still
    # show the picker, not redirect to that image's show page.
    def index_display_opts(opts, _query)
      { grid: true, cache: false,
        include: [:user, { observations: :name }] }.
        merge(opts).
        merge(always_index: true)
    end

    def all_users?
      params[:all_users] == "1"
    end

    # Forcing `order_by` (rather than leaving it to pick up
    # `Query::Images`' own default) guarantees `other_filter_param_
    # present?` always takes the `create_query_from_url_params`
    # branch -- a fresh query every request, filtered by `by_user` or
    # not, instead of `sorted_index`'s session/bookmark-reusing
    # `find_or_create_query`.
    def force_index_filter_params
      params[:order_by] ||= "updated_at"
      params[:by_user] ||= @user.id.to_s unless all_users?
    end

    def render_index_view
      render(Views::Controllers::Images::Reuse::Index.new(
               target: @target, user: @user,
               pagination_data: @pagination_data, objects: @objects,
               all_users: all_users?
             ))
    end

    def render_invalid_image_id
      flash_error(:runtime_image_reuse_invalid_id.t(id: params[:id]))
      reload_and_render_invalid
    end

    def reload_and_render_invalid
      force_index_filter_params
      build_index_with_query
      self.status = :unprocessable_content
    end

    ############################################################################
    # Observation-specific reflection handling: a reflection's images
    # mirror its source (#4214), so reusing an image on one works on
    # its companion, as Edit does.

    def reflection_target?
      @target.is_a?(::Observation) && @target.reflection?
    end

    def redirect_reflection_to_companion
      companion = reflection_companion
      return unless companion

      redirect_to(images_reuse_path(target_type: "Observation",
                                    target_id: companion.id))
    end

    # The target an attach lands on: a reflection's companion, so the
    # chosen image isn't lost; nil after redirecting on failure.
    def attach_target
      return @target unless reflection_target?

      reflection_companion
    end

    # The reflection's companion, found or created, with a flash saying
    # which; nil after redirecting when it can't be created.
    def reflection_companion
      companion, notice = find_or_create_reuse_companion
      flash_notice(notice.t)
      companion
    rescue ActiveRecord::RecordInvalid => e
      flash_error(e.record.errors.full_messages.join("; "))
      redirect_to(permanent_observation_path(id: @target.id))
      nil
    end

    # [companion, flash tag]
    def find_or_create_reuse_companion
      builder = Observation::Companion.new(@target, @user,
                                           admin: in_admin_mode?)
      if (companion = builder.existing)
        [companion, :image_reuse_on_reflection_companion_existing]
      else
        [builder.create, :image_reuse_on_reflection_companion_created]
      end
    end

    ############################################################################
    # Response shaping per target type -- `attach_image_to_target?`/
    # `detach_image_from_target` (from the `Attachable` concern) make
    # the association change; everything here is what to flash and
    # where to redirect for each target.

    def attach_image_to_target_type(image)
      case params[:target_type]
      when "Observation" then attach_reused_observation_image(image)
      when "GlossaryTerm" then attach_reused_glossary_term_image(image)
      when "User" then attach_reused_profile_image(image)
      when "Project" then attach_reused_project_image(image)
      end
    end

    def attach_reused_observation_image(image)
      attach_image_to_target?(image)
      strip_gps_if_hidden(image)
      redirect_to(permanent_observation_path(id: @target.id))
    end

    def strip_gps_if_hidden(image)
      return unless @target.gps_hidden

      error = image.strip_gps!
      flash_error(:runtime_failed_to_strip_gps.t(msg: error)) if error
    end

    def attach_reused_glossary_term_image(image)
      if attach_image_to_target?(image)
        redirect_to(edit_glossary_term_path(@target.id))
      else
        flash_error(:runtime_no_save.t(type: :glossary_term))
        reload_and_render_invalid
      end
    end

    def attach_reused_profile_image(image)
      if @target.image == image
        flash_notice(:runtime_no_changes.t)
      else
        attach_image_to_target?(image)
        flash_notice(:runtime_image_reuse_success.t(id: image.id))
      end
      redirect_to(user_path(@target.id))
    end

    def attach_reused_project_image(image)
      if @target.image == image
        flash_notice(:runtime_no_changes.t)
      else
        attach_image_to_target?(image)
        flash_notice(:runtime_image_reuse_success.t(id: image.id))
      end
      redirect_to(project_path(@target.id))
    end

    ############################################################################
    # Response shaping for detach. Observation keeps the full-page
    # redirect shape the rest of its attach/detach uses (out of scope
    # for the async staged-upload gallery); the other three targets
    # use that gallery's remove button, so they respond turbo_stream,
    # replacing their current-image(s) display in place.

    def respond_to_detach
      if params[:target_type] == "Observation"
        redirect_to(permanent_observation_path(id: @target.id))
      else
        render_current_image_turbo_stream
      end
    end

    def flash_detach_success(image)
      flash_notice(:runtime_image_remove_success.t(id: image.id))
    end
  end
end
