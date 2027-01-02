# frozen_string_literal: true

# Shared "pick an existing image to attach" index, serving the
# observation, glossary_term, profile, and project pages.
# `target_type`/`target_id` query params pick the target. See
# `Images::Attachable::TARGET_MODELS`. `index` is an index with
# interactions, the same shape as `Observations::IdentifyController`.
# `update` is a RESTful member action on the image, `POST
# /images/:id/reuse`. It attaches the image right away for
# Observation/GlossaryTerm. For Project/Profile it redirects back to
# the edit form carrying the picked id; nothing attaches until that
# form submits.
module Images
  class ReuseController < ApplicationController
    include Attachable

    # This grid is for picking, not browsing -- ignore the viewer's
    # own index per-page preference and always show a fixed, generous
    # page size.
    GRID_NUM_PER_PAGE = 60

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

    # Forced false for targets that don't offer the toggle (see
    # Index::Grid::HIDDEN_ALL_USERS_TOGGLE_TARGETS) -- otherwise a
    # hand-crafted URL could still trigger the slow unscoped search.
    def all_users?
      return false unless
        Views::Controllers::Images::Reuse::Index::Grid.
        show_all_users_toggle?(@target)

      params[:all_users] == "1"
    end

    def pattern_param
      params.permit(:pattern)[:pattern]
    end

    # The generic :pattern fast-path skips create_query_from_url_params,
    # which is what combines pattern with the by_user forced above.
    def pattern_param_present?
      false
    end

    # Overrides `@user.layout_count`, which
    # `ApplicationController::Indexes#num_per_page` uses for every
    # other grid. `index_display_opts` always forces `grid: true`, so
    # this is the only value this controller's index uses.
    def num_per_page(_display_opts)
      GRID_NUM_PER_PAGE
    end

    # Forcing `order_by` (rather than leaving it to pick up
    # `Query::Images`'s default) guarantees `other_filter_param_
    # present?` always takes the `create_query_from_url_params`
    # branch -- a fresh query every request, filtered by `by_user` or
    # not, instead of `sorted_index`'s session/bookmark-reusing
    # `find_or_create_query`.
    def force_index_filter_params
      params[:order_by] ||= "updated_at"
      params[:by_user] ||= @user.id.to_s unless all_users?
    end

    # `format.turbo_stream` is the Reuse pane opened from any form
    # (content-pane_controller.js's `open`/`refresh` fetches) -- same
    # query/pagination, rendered without page chrome, inserted before
    # `#content` (the header stand-in) and `#footer` (the grid)
    # instead of a full-page visit.
    def render_index_view
      respond_to do |format|
        format.html { render(index_view) }
        format.turbo_stream { render(turbo_stream: pane_update_stream) }
      end
    end

    def index_view
      Views::Controllers::Images::Reuse::Index.new(
        target: @target, user: @user,
        pagination_data: @pagination_data, objects: @objects,
        all_users: all_users?, pattern: pattern_param
      )
    end

    # Removing any already-open pane/header before inserting the new
    # ones covers both the first open (no-op remove) and a refresh
    # (pagination/all-users change) -- no need to tell the two apart.
    def pane_update_stream
      [turbo_stream.remove("reuse_panel"),
       turbo_stream.remove("content_pane_header"),
       turbo_stream.before("content", pane_header_component),
       turbo_stream.before("footer", pane_body_component)]
    end

    def pane_header_component
      Views::Controllers::Images::Reuse::Index::Pane::Header.new(
        target: @target
      )
    end

    def pane_body_component
      Views::Controllers::Images::Reuse::Index::Pane.new(
        target: @target, user: @user,
        pagination_data: @pagination_data, objects: @objects,
        all_users: all_users?, request_url: request.original_url,
        checked_image_ids: checked_image_ids, pattern: pattern_param
      )
    end

    # The calling form's current good_image_ids (already-attached
    # images plus ones staged this session), threaded through by
    # content-pane_controller.js so the pane can pre-check the
    # matching boxes.
    def checked_image_ids
      params[:good_image_ids].to_s.split.map(&:to_i)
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
    # Response shaping per target type. `attach_image_to_target?`
    # makes the association change for Observation/GlossaryTerm.
    # Everything here is what to flash and where to redirect.

    def attach_image_to_target_type(image)
      case params[:target_type]
      when "Observation" then attach_reused_observation_image(image)
      when "GlossaryTerm" then attach_reused_glossary_term_image(image)
      when "User" then attach_reused_profile_image(image)
      when "Project" then attach_reused_project_image(image)
      end
    end

    def attach_reused_observation_image(image)
      if attach_image_to_target?(image)
        strip_gps_if_hidden(image)
      else
        flash_error(:runtime_no_save.t(type: :observation))
      end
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

    # Doesn't attach anything. Profile's image slot stages a reuse
    # pick the same way it stages an upload. Only the edit form's
    # Save writes it to the db.
    def attach_reused_profile_image(image)
      redirect_to(edit_account_profile_path(image_id: image.id))
    end

    # Same staging as above, for Project's image slot. A persisted
    # project redirects back to its Admin/Details page. A new,
    # unpersisted project, see Attachable#find_target!, redirects
    # back to the create form instead.
    def attach_reused_project_image(image)
      if @target.persisted?
        redirect_to(project_admin_path(project_id: @target.id,
                                       image_id: image.id))
      else
        redirect_to(new_project_path(image_id: image.id))
      end
    end
  end
end
