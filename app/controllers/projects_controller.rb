# frozen_string_literal: true

class ProjectsController < ApplicationController
  self.create_button_in_rubric = true

  include ::Locationable
  include Validators
  include Creation

  before_action :login_required
  before_action :store_location, only: [:show]

  ##############################################################################
  # INDEX
  #
  def index
    build_index_with_query
  end

  # Overrides `ApplicationController::Indexes#render_index_view` so
  # `show_index_of_objects` renders the Phlex `Index` class.
  def render_index_view
    @objects.each(&:strict_loading!)
    render(Views::Controllers::Projects::Index.new(
             query: @query, pagination_data: @pagination_data,
             objects: @objects,
             observation_counts: ObservationCounter.counts_for(@objects)
           ))
  end

  # Sort options for the index page. Read by `add_sorter` in the
  # view. Each key must resolve to `Project.order_by_<key>`.
  def index_sort_options
    self.class.sort_options
  end

  # Class-level cousin of `#index_sort_options` so foreign callers
  # can borrow the table without instantiating the controller.
  # `Observations::ProjectsController#edit` uses it to sort the
  # `@all_projects` query when listing projects for an observation.
  def self.sort_options
    [
      ["name",                :sort_by_title.l],
      ["created_at",          :sort_by_created_at.l],
      ["updated_at",          :sort_by_updated_at.l],
      ["summary",             :sort_by_summary.l],
      ["recent_observation",  :sort_by_recent_observation.l]
    ].freeze
  end

  private

  def index_display_opts(opts, _query)
    { letters: true,
      num_per_page: 50,
      include: :user }.merge(opts)
  end

  public ####################################################################

  # Display project by itself.
  # Linked from: observations/show, list_projects
  # Inputs: params[:id] (project)
  # Outputs: @project
  def show
    return unless find_project!

    set_ivars_for_show
    render(Views::Controllers::Projects::Show.new(
             project: @project, user: @user,
             drafts: @drafts, comments: @comments.to_a,
             object_names: @object_names
           ))
  end

  ##############################################################################

  # rubocop:disable MO/NoLongCommentBlock
  # Form to create a project.
  # Linked from: list_projects
  # Inputs:
  #   params[:id] (project id)
  #   params[:project][:title]
  #   params[:project][:summary]
  # Success:
  #   Redirects to show_project.
  # Failure:
  #   Renders add_project again.
  #   Outputs: @project
  # def add_project
  # rubocop:enable MO/NoLongCommentBlock
  def new
    @project = Project.new
    # A reuse pick redirects here with image_id, staged the same
    # as a fresh upload. Reset drops back with no image_id.
    staged_image = Image.safe_find(params[:image_id]) if
      params[:image_id].present?
    @image_id_staged = staged_image.present?
    @show_reset_link = @image_id_staged && @project.image.present?
    @project.image = staged_image if staged_image
    @project_dates_any = true
    render_new_view
  end

  # rubocop:disable MO/NoLongCommentBlock
  # Form to edit a project
  # Linked from: show_project
  # Inputs:
  #   params[:id]
  #   params[:project][:title]
  #   params[:project][:summary]
  # Success:
  #   Redirects to show_project.
  # Failure:
  #   Renders edit_project again.
  #   Outputs: @project
  # def edit_project
  # The Admin tab's Details sub-tab is now the canonical edit URL.
  # Redirect any legacy /projects/:id/edit links there. Issue #4148.
  # rubocop:enable MO/NoLongCommentBlock
  def edit
    return unless find_project_and_where!

    redirect_to(project_admin_path(project_id: @project.id))
  end

  def create
    title = params[:project][:title].to_s
    project = Project.find_by_title(title)
    user_group = UserGroup.find_by_name(title)
    admin_name = "#{title}.admin"
    admin_group = UserGroup.find_by_name(admin_name)
    if title.blank?
      flash_error(:add_project_need_title.t)
    elsif project
      flash_error(:add_project_already_exists.t(title: project.title))
    elsif ProjectConstraints.new(params).ends_before_start?
      flash_error(:add_project_ends_before_start.t)
    elsif user_group
      flash_error(:add_project_group_exists.t(group: title))
    elsif admin_group
      flash_error(:add_project_group_exists.t(group: admin_name))
    else
      return create_project(title, admin_name, params[:project][:place_name])
    end
    @project = Project.new(project_params)
    @project_dates_any = params[:project][:dates_any].downcase == "true"
    # Echo the entered location back on reload, same as
    # Creation#cleanup_failed_project_creation -- title/group-name
    # failures land here too, and Project#place_name= has no
    # free-text fallback for an unresolved name (see that method's
    # comment for why raw_place_name exists at all).
    @raw_place_name = params[:project][:place_name]
    @project.image = new_attached_image(:project)
    render_new_view_invalid
  end

  def update
    return unless find_project_and_where!

    return redirect_to(project_path(@project.id)) unless permission!(@project)

    @summary = params[:project][:summary]
    @field_slip_prefix = params[:project][:field_slip_prefix]
    old_image = assign_new_attached_image
    if valid_title && valid_where && valid_dates
      if @project.update(project_create_params)
        override_fixed_dates
        @project.save
        persist_image_copyright_edit!
        log_project_image_change(old_image)
        @project.log_update
        update_alert_subscriptions
        flash_notice(:runtime_edit_project_success.t(id: @project.id))
        return redirect_to(update_redirect_path)
      else
        flash_object_errors(@project)
      end
    end
    render_edit_view_invalid
  end

  # Sets `@show_reset_link` before any save attempt, so a validation
  # failure's re-render still knows whether there's an existing image
  # to offer Reset back to. Returns the pre-request image, for
  # log_project_image_change.
  def assign_new_attached_image
    old_image = @project.image
    @project.image =
      new_attached_image(:project, current_image: old_image)
    @show_reset_link = @project.image_id_changed? && old_image.present?
    old_image
  end

  # Callback to destroy a project.
  # Linked from: show_project, observations/show
  # Redirects to observations/show.
  # Inputs: params[:id]
  # Outputs: none
  # def destroy_project
  def destroy
    return unless find_project_and_where!

    if !permission!(@project)
      redirect_to(project_path(@project.id))
    # Refetch fresh (non-strict_loading) for the destroy cascade.
    elsif !Project.find(@project.id).destroy
      flash_error(:destroy_project_failed.t)
      redirect_to(project_path(@project.id))
    else
      @project.log_destroy
      flash_notice(:destroy_project_success.t)
      redirect_to(projects_path(q: q_param))
    end
  end

  private ############################################################

  def project_params
    params.require(:project).permit(
      :open_membership, :title, :summary, :field_slip_prefix, :place_name,
      :location_id,
      :"start_date(1i)", :"start_date(2i)", :"start_date(3i)",
      :"end_date(1i)", :"end_date(2i)", :"end_date(3i)"
    )
  end

  def render_new_view(status: :ok, **render_opts)
    render(Views::Controllers::Projects::New.new(
             project: @project, user: @user, dates_any: @project_dates_any,
             dubious_where_reasons: @dubious_where_reasons,
             raw_place_name: @raw_place_name,
             show_reset_link: @show_reset_link || false
           ),
           status: status, **render_opts)
  end

  # `@project.image` already holds the resolved desired state by the
  # time `update` calls this. Only logs which kind of change it was.
  # User has no rss_log, so Profile needs no equivalent.
  def log_project_image_change(old_image)
    return if @project.image == old_image

    if @project.image.nil?
      old_image.current_user = @user
      old_image.log_remove_from(@project)
    else
      @project.image.current_user = @user
      freshly_uploaded = params.dig(:project, :image, :file).present?
      @project.image.send(freshly_uploaded ? :log_create_for : :log_reuse_for,
                          @project)
    end
  end

  # Re-renders the Admin/Details page on validation failure so the
  # user sees the same sub-tab/Admin context they submitted from.
  # Issue #4148.
  def render_edit_view(status: :ok, **render_opts)
    @start_date_fixed = @project.start_date.present?
    @end_date_fixed = @project.end_date.present?
    @project_dates_any = !@start_date_fixed && !@end_date_fixed
    render(Views::Controllers::Projects::Admin::Show.new(
             project: @project, user: @user,
             dates_any: @project_dates_any,
             dubious_where_reasons: @dubious_where_reasons,
             raw_place_name: @raw_place_name,
             show_reset_link: @show_reset_link || false
           ),
           status: status, **render_opts)
  end

  def set_ivars_for_show
    @canonical_url = "#{MO.http_domain}/projects/#{@project.id}"
    @is_member = @project.member?(@user)
    @is_admin = @project.is_admin?(@user)
    @drafts = NameDescription.joins(:admin_groups).
              where("name_description_admins.user_group_id":
                    @project.admin_group_id).
              includes(:name, :user).to_a
    # Save a lookup in comments_for_object
    @comments = @project.comments&.sort_by(&:created_at)&.reverse
    # Matches for the list-search autocompleter
    @object_names = @project.observations.joins(:name).
                    select(Name[:text_name], Name[:id]).distinct.
                    order(Name[:text_name]).to_a
  end

  ##############################################################################
  #
  #  :section: update, edit private methods
  #
  ##############################################################################

  def project_create_params
    params.require(:project).
      permit(:title, :summary, :open_membership, :field_slip_prefix,
             :add_automatically,
             "start_date(1i)", "start_date(2i)", "start_date(3i)",
             "end_date(1i)", "end_date(2i)", "end_date(3i)")
  end

  def find_project!
    @project = Project.show_includes.safe_find(params[:id].to_s) ||
               flash_error_and_goto_index(Project, params[:id].to_s)
  end

  def find_project_and_where!
    find_project!
    @where = @project&.location&.display_name || ""
  end

  # Same offramp as create's finalize_saved_project: once the location
  # has been resolved-or-confirmed-clean and still doesn't match an
  # existing one, send the user to build it rather than leaving the
  # project permanently location-less with no path to fix that.
  # Whether this admin is one of the people the project's alerts go to
  # (#5416, #5721). A checkbox on the Admin tab's form, so it saves
  # with everything else there rather than behind a second Save.
  def update_alert_subscriptions
    wanted = params.permit(:alert_subscription)[:alert_subscription]
    return if wanted.nil? || !@project.is_admin?(@user)

    @project.alerts_for(@user, ActiveModel::Type::Boolean.new.cast(wanted))
  end

  def update_redirect_path
    if @project.location.nil? && @raw_place_name.present?
      new_location_path(where: @raw_place_name, set_project: @project.id)
    else
      project_path(@project.id)
    end
  end

  def override_fixed_dates
    @project.start_date = nil if params[:project][:dates_any] == "true" ||
                                 params.dig(:start_date, :fixed) == "false"
    @project.end_date = nil if params[:project][:dates_any] == "true" ||
                               params.dig(:end_date, :fixed) == "false"
  end
end
