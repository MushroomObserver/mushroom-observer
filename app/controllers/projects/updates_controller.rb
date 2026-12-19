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
               unreviewed_ids: unreviewed_ids(results[:observations]),
               unreviewed_count: unreviewed_count,
               candidate_count: candidate_count
             ))
    end

    # The page shows the number stored when iNat last answered, so this
    # is how a project admin asks again after changing something there.
    # The job answers by replacing the count on the page, which keeps
    # the request off iNat and the grid where it was.
    def refresh_count
      site = inat_site || start_inat_site
      return head(:not_found) unless site

      look_up_targets_first(site)
      InatCandidateCountJob.count_later(site)
      respond_to do |format|
        format.turbo_stream { render(turbo_stream: count_status_update) }
        format.html do
          flash_notice(:project_updates_count_refreshing.t)
          redirect_to(updates_path)
        end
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

    # Says a coordinator has looked at an Observation that arrived
    # unattended. The row leaves the page, the way an added
    # candidate does (#5853).
    def review_observation
      obs = Observation.safe_find(params[:id])
      return head(:not_found) unless obs

      @project.mark_observation_reviewed(obs)
      render_footer_update(obs)
    end

    # Clears the review queue: members are marked reviewed, and the
    # candidates listed beside them are added, already reviewed.
    def review_all
      count = @project.mark_reviewed(
        Observation.project_unreviewed(@project).pluck(:id)
      ) + bulk_add_candidates(Observation.project_new_candidates(@project))
      flash_notice(:project_updates_reviewed_all.t(count: count))
      redirect_to(project_updates_path(project_id: @project.id,
                                       **filter_query_params))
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
      count = bulk_add_candidates(add_all_scope)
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

    # Not a flash: nothing would take a flash down when the count
    # lands, and this goes with the region the count replaces.
    def count_status_update
      turbo_stream.update(
        Views::Controllers::Projects::Candidates::STATUS_ID,
        view_context.tag.p(:project_updates_count_refreshing.t,
                           class: "mt-2 text-muted")
      )
    end

    # The iNat row the count counts. Not narrowed to importing rows:
    # a row with no count is not importing, and it is the one with a
    # count to ask for.
    def inat_site
      return @inat_site if defined?(@inat_site)

      @inat_site = @project.project_external_sites.
                   find_by(external_site: ExternalSite.inaturalist)
    end

    # A project with constraints can be counted before anyone has saved
    # its External Sites form, and the count is stored on this row.
    # Settings left at their defaults, so the form keeps whatever the
    # admin has typed and not yet saved.
    def start_inat_site
      site = @project.project_external_sites.
             new(external_site: ExternalSite.inaturalist)
      return unless site.configured? && site.save

      @inat_site = site
    end

    # A count waits on every target having a saved iNat lookup, so a
    # project still missing one has nothing for the count job to ask
    # for. The lookup job queues the count itself when it finishes.
    def look_up_targets_first(site)
      return unless Inat::CandidateCount.for(project_site: site).incomplete?

      InatTargetLookupJob.look_up_later(@project)
    end

    # The observation list the Updates tab is currently showing.
    def current_scope
      updates_query.scope
    end

    def updates_query
      @updates_query ||= create_query(:Observation, query_attr => @project.id)
    end

    # One list: what is waiting to be added, and what arrived
    # unattended and has had nobody look at it (#5853).
    def query_attr
      show_excluded? ? :project_excluded : :project_review_queue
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

    # Excluded rows are not candidates, so Add All on that list
    # adds them back; otherwise it adds what is waiting to be
    # added, which the review queue holds alongside members.
    def add_all_scope
      return Observation.project_excluded(@project) if show_excluded?

      Observation.project_new_candidates(@project)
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

    # The excluded list shows neither count.
    def unreviewed_count
      return 0 if show_excluded?

      @unreviewed_count ||=
        Observation.project_unreviewed(@project).count
    end

    def candidate_count
      return 0 if show_excluded?

      @candidate_count ||=
        Observation.project_new_candidates(@project).count
    end

    # Which rows on this page of the list are members waiting to
    # be looked at rather than candidates waiting to be added.
    def unreviewed_ids(observations)
      ids = observations.map(&:id)
      return [] if ids.empty?

      Observation.project_unreviewed(@project).where(id: ids).
        reorder(nil).pluck(:id)
    end

    def add_candidate_members(obs)
      return unless obs.occurrence_id

      bulk_add_candidates(Observation.project_new_candidates(@project).
                          where(occurrence_id: obs.occurrence_id))
    end
  end
end
