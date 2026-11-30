# frozen_string_literal: true

module Projects
  class UpdatesController < ApplicationController
    include Projects::TabCountsRefreshable

    before_action :login_required
    before_action :set_project
    before_action :require_admin

    def index
      results = build_index_results
      # Stores the query so clicking into an observation from here
      # carries q: and its prev/next pager stays in this project's
      # list, instead of falling back to whatever query was in the
      # session before.
      update_stored_query(updates_query)
      render(Views::Controllers::Projects::Updates::Index.new(
               project: @project, user: @user, results: results,
               show_excluded: show_excluded?,
               inat_site: inat_import_site,
               inat_candidates: inat_candidates
             ))
    end

    # The count is cached for ten minutes, so this is how a project
    # admin asks iNat again after changing something there. A full-page
    # redirect would answer too, but re-rendering the region in place
    # keeps the grid and the page's scroll position.
    def refresh_count
      site = inat_import_site
      return head(:not_found) unless site

      candidates = Inat::CandidateCount.for(project_site: site, force: true)
      flash_notice(:project_updates_count_refreshed.t)
      respond_to do |format|
        format.turbo_stream { render_candidates_update(site, candidates) }
        format.html { redirect_to(updates_path) }
      end
    end

    # Single observation add via Turbo. If excluded, un-excludes as a side
    # effect inside Project#add_observation. The list shows one member
    # per occurrence, so the occurrence's other candidates come too.
    def add_observation
      obs = Observation.safe_find(params[:id])
      if obs
        @project.add_observation(obs)
        add_candidate_members(obs)
        render_footer_update(obs)
      else
        head(:not_found)
      end
    end

    # Single observation exclude via Turbo.
    def exclude_observation
      obs = Observation.safe_find(params[:id])
      if obs
        @project.exclude_observation(obs)
        render_footer_update(obs)
      else
        head(:not_found)
      end
    end

    # Bulk add all observations on the current filtered list, including
    # occurrence members the list hides behind their primary.
    def add_all
      count = bulk_add_candidates(Observation.public_send(query_attr,
                                                          @project))
      flash_notice(:project_updates_added_all.t(count: count))
      redirect_to(project_updates_path(project_id: @project.id,
                                       **filter_query_params))
    end

    private

    def set_project
      @project = find_or_goto_index(Project, params[:project_id])
    end

    def show_excluded?
      ActiveModel::Type::Boolean.new.cast(params[:show_excluded]) == true
    end

    def filter_query_params
      { show_excluded: show_excluded? }
    end

    def updates_path
      project_updates_path(project_id: @project.id, **filter_query_params)
    end

    # The iNat row a project may import from, which is what the count
    # counts. A project with no such row has no count and no button.
    def inat_import_site
      return @inat_import_site if defined?(@inat_import_site)

      @inat_import_site = @project.project_external_sites.importing.
                          find_by(external_site: ExternalSite.inaturalist)
    end

    def inat_candidates
      site = inat_import_site
      return nil unless site

      Inat::CandidateCount.for(project_site: site)
    end

    def render_candidates_update(site, candidates)
      view = Views::Controllers::Projects::Updates::InatCandidates
      render(turbo_stream: [
               turbo_stream.replace(
                 view::REGION_ID,
                 view.new(project: @project, project_site: site,
                          candidates: candidates)
               ),
               turbo_stream_flash_update
             ])
    end

    # The observation list the Updates tab is currently showing.
    def current_scope
      updates_query.scope
    end

    def updates_query
      @updates_query ||= create_query(:Observation, query_attr => @project.id)
    end

    def query_attr
      show_excluded? ? :project_excluded : :project_new_candidates
    end

    def build_index_results
      scope = current_scope
      pagination = build_pagination(scope)
      obs_page = paginated_observations(scope, pagination)
      { observations: obs_page,
        pagination: pagination,
        current_count: pagination.num_total }
    end

    def build_pagination(scope)
      pagination = PaginationData.new(
        number_arg: :page,
        number: params[:page],
        num_per_page: calc_layout_params["count"]
      )
      pagination.num_total = scope.count
      pagination
    end

    def paginated_observations(scope, pagination)
      scope.
        offset(pagination.from).
        limit(pagination.num_per_page).
        includes(Observation.grid_box_includes).to_a
    end

    def require_admin
      return if @project&.is_admin?(@user)

      flash_error(:permission_denied.t)
      redirect_to(project_path(@project))
    end

    def render_footer_update(obs)
      respond_to do |format|
        format.turbo_stream do
          render(turbo_stream: [
                   turbo_stream.remove("box_#{obs.id}"),
                   turbo_stream.update("project_updates_count",
                                       count_label_for_current_scope),
                   turbo_stream_project_tabs("updates")
                 ])
        end
        format.html do
          redirect_back_or_to(
            project_updates_path(project_id: @project.id,
                                 **filter_query_params)
          )
        end
      end
    end

    def count_label_for_current_scope
      count = current_scope.count
      key = count_label_key
      key.t(count: count)
    end

    def count_label_key
      return :project_updates_excluded_count if show_excluded?

      :project_updates_count
    end

    def bulk_add_candidates(scope)
      @project.bulk_add_observations(scope.pluck(:id))
    end

    def add_candidate_members(obs)
      return unless obs.occurrence_id

      bulk_add_candidates(Observation.project_new_candidates(@project).
                          where(occurrence_id: obs.occurrence_id))
    end
  end
end
