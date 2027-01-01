# frozen_string_literal: true

class FieldSlipsController < ApplicationController
  self.create_button_in_rubric = true

  include Show
  include Index
  include ObservationHandling
  include FieldSlipProjectJoinable

  before_action :login_required
  # Disable cop: all these methods are defined in files included above.
  # rubocop:disable Rails/LexicallyScopedActionFilter
  before_action :set_field_slip, only: [:edit, :update, :destroy]
  before_action :require_edit_permission, only: [:edit, :update, :destroy]
  before_action :login_required, except: [:show]
  # rubocop:enable Rails/LexicallyScopedActionFilter

  # GET /field_slips or /field_slips.json
  #
  # #index - defined in Application Controller

  # GET /field_slips/new
  def new
    @field_slip = FieldSlip.new
    @field_slip.current_user = @user
    @field_slip.code = submitted_code.upcase if submitted_code
    @field_slip.field_slip_name = params[:name]
    @species_list = params[:species_list]
    @field_slip.project = Project.safe_find(params[:project]) ||
                          @field_slip.project
    @recent_observations = recent_observations_for_field_slip
    project = @field_slip.project
    if project
      flash_notice(:field_slip_project_success.t(title: project.title))
    else
      flash_notice(:field_slip_cant_join_project.t)
    end
    render_new_view
  end

  # GET /field_slips/1/edit
  def edit
    @recent_observations = recent_edit_observations
    render_edit_view
  end

  # POST /field_slips or /field_slips.json
  def create
    @field_slip = FieldSlip.new(field_slip_params)
    @field_slip.current_user = @user
    @field_slip.update_project
    check_project_membership

    return create_deferred_for_add_images if adding_images?

    respond_to do |format|
      if check_last_obs && @field_slip.save
        format.html do
          html_create
        end
        format.json { render(:show, status: :created, location: @field_slip) }
      else
        format.html { render_new_view_invalid }
        format.json do
          render(json: @field_slip.errors, status: :unprocessable_content)
        end
      end
    end
  end

  # PATCH/PUT /field_slips/1 or /field_slips/1.json
  def update
    respond_to do |format|
      if check_last_obs && @field_slip.update(field_slip_params)
        format.html { html_update }
        format.json { render(:show, status: :ok, location: @field_slip) }
      else
        @field_slip.reload
        format.html { render_edit_view_invalid }
        format.json do
          render(json: @field_slip.errors, status: :unprocessable_content)
        end
      end
    end
  end

  # DELETE /field_slips/1 or /field_slips/1.json
  def destroy
    @field_slip.destroy!
    respond_to do |format|
      format.html do
        redirect_to(field_slips_url,
                    notice: :field_slip_destroyed.t)
      end
      format.json { head(:no_content) }
    end
  end

  private

  # The code-only entry form submits a namespaced field_slip[code];
  # a QR-code scan link uses a flat ?code= query param.
  def submitted_code
    permitted = params.permit(:code, field_slip: [:code])
    permitted[:code] || permitted.dig(:field_slip, :code)
  end

  def adding_images?
    params[:commit] == :field_slip_add_images.t
  end

  # "Add images" defers field-slip creation: redirect to the observation
  # form carrying the code, and stop. observations#create creates the slip —
  # with its project (from the code prefix) and its occurrence — only when
  # the observation is saved, so abandoning the form leaves no orphan slip.
  # An invalid code is rejected here rather than after the whole obs form.
  def create_deferred_for_add_images
    return render_new_view_invalid unless @field_slip.valid?

    redirect_to(new_observation_url(
                  field_code: @field_slip.code,
                  place_name: place_name,
                  date: extract_date,
                  notes: field_slip_notes.compact_blank!,
                  species_list: params[:species_list],
                  collector: field_slip_collector_string
                ))
  end

  def render_new_view(**render_opts)
    # The `:new` action populates these; the `:create` validation-
    # failure path and the project-gaps path enter through render_
    # new_phlex without running `:new`, so backfill from params /
    # the user's recent activity.
    @species_list ||= params[:species_list]
    @recent_observations ||= recent_observations_for_field_slip
    render(
      Views::Controllers::FieldSlips::New.new(
        field_slip: @field_slip,
        species_list: @species_list,
        recent_observations: @recent_observations,
        field_slip_project_gaps: @field_slip_project_gaps,
        field_slip_occurrence: @field_slip_occurrence
      ),
      **render_opts
    )
  end

  def render_edit_view(**render_opts)
    # The `:edit` action populates `@recent_observations`; the
    # `:update` validation-failure and project-gaps re-render
    # paths skip it, so backfill via the same query the action uses.
    @recent_observations ||= recent_edit_observations
    render(
      Views::Controllers::FieldSlips::Edit.new(
        field_slip: @field_slip,
        recent_observations: @recent_observations,
        field_slip_project_gaps: @field_slip_project_gaps,
        field_slip_occurrence: @field_slip_occurrence
      ),
      **render_opts
    )
  end

  def html_update
    if params[:commit] == :field_slip_create_obs.t
      redirect_to(new_observation_url(
                    field_code: @field_slip.code,
                    place_name: place_name,
                    date: extract_date,
                    notes: field_slip_notes.compact_blank!,
                    collector: field_slip_collector_string
                  ))
    else
      sync_selected_observations
      update_observation_fields
      redirect_or_render_field_slip_update
    end
  end

  def redirect_or_render_field_slip_update
    if @field_slip_project_gaps
      flash_notice(:field_slip_updated.t)
      # A same-URL 200 render on a Turbo-enabled form hangs Turbo Drive
      # (see turbo_submit_forms.md) -- needs a non-2xx status even
      # though nothing actually "failed" yet; the field slip just
      # isn't fully resolved until the user handles the project gaps.
      render_edit_view_invalid
    else
      redirect_to(field_slip_url(@field_slip),
                  notice: :field_slip_updated.t)
    end
  end

  def place_name
    str = params[:field_slip][:location]
    @place_name ||= @field_slip.project&.check_for_alias(str, Location) || str
  end

  def set_field_slip
    @field_slip = FieldSlip.find(params[:id])
    # Set for every edit/update/destroy flow (not just the edit action):
    # update's validation-failure path re-renders :edit without running
    # edit, and update_project runs on a code change during update — both
    # need current_user for the Project dropdown / association. See #4436.
    @field_slip.current_user = @user
  end

  # Gate edit/update/destroy. Site admins (admin mode) may always act,
  # matching the edit-icon visibility rule in add_edit_icons. See #4436.
  def require_edit_permission
    return if in_admin_mode? || @field_slip.can_edit?(@user)

    redirect_to(field_slip_url(id: @field_slip.id))
  end

  def html_create
    if params[:commit] == :field_slip_quick_create_obs.t
      quick_create_observation
    else
      attach_selected_observations
      update_observation_fields
      obs = @field_slip.observation
      check_for_species_list(obs, params[:species_list]) if obs
      msg = :field_slip_created.t(code: @field_slip.code)
      if @field_slip_project_gaps
        flash_notice(msg)
        # A same-URL 200 render on a Turbo-enabled form hangs Turbo Drive
        # (see turbo_submit_forms.md) -- needs a non-2xx status even
        # though nothing actually "failed" yet; the field slip just
        # isn't fully resolved until the user handles the project gaps.
        render_new_view_invalid
      elsif obs
        redirect_to(permanent_observation_url(obs), notice: msg)
      else
        redirect_to(field_slip_url(@field_slip), notice: msg)
      end
    end
  end

  def check_for_species_list(obs, species_list)
    sl = SpeciesList.safe_find(species_list)
    sl.observations << obs if sl
  end

  def extract_date
    fs_params = params[:field_slip]
    date = nil
    if fs_params["date(1i)"]
      date = Date.new(fs_params["date(1i)"].to_i,
                      fs_params["date(2i)"].to_i,
                      fs_params["date(3i)"].to_i)
    end
    date
  end

  def field_slip_notes
    FieldSlipNotesBuilder.new(params, @field_slip).assemble
  end

  # Resolved field-slip collector: a User, a free-text String, or nil.
  # Stored in the observation's collector column, not in notes (#4211).
  def field_slip_collector
    FieldSlipNotesBuilder.new(params, @field_slip).collector
  end

  # Display string for the resolved collector, for carrying through the
  # new-observation form redirect.
  def field_slip_collector_string
    Observation.collector_attrs(field_slip_collector)[:collector]
  end

  # Candidates exclude the field slip's current observations (shown
  # already, in the other grid) and any observation that belongs to a
  # different occurrence -- selecting one would silently steal it from
  # that occurrence (see FieldSlipsController::ObservationHandling).
  def recent_edit_observations
    current_ids = @field_slip.observation_ids
    ObservationView.where(user: @user).
      where.not(observation_id: current_ids).
      joins(:observation).where(observations: { occurrence_id: nil }).
      order(last_view: :desc).limit(4).
      includes(observation: [:name, :user, :location,
                             :thumb_image,
                             { occurrence: :field_slip }]).
      filter_map(&:observation)
  end

  def recent_observations_for_field_slip
    ObservationView.where(user: @user).
      joins(:observation).where(observations: { occurrence_id: nil }).
      order(last_view: :desc).limit(4).
      includes(observation: [:name, :user, :location,
                             :thumb_image,
                             { occurrence: :field_slip }]).
      filter_map(&:observation)
  end

  # Only allow a list of trusted parameters through.
  def field_slip_params
    params.require(:field_slip).permit(:project_id, :code)
  end

  def check_project_membership
    join_field_slip_project(@field_slip&.project)
  end
end
