# frozen_string_literal: true

#  ==== A project's relationship with each external site (#5416)
#
#  index::   what the project already holds from each site, plus the
#            configuration for the sites MO can act on
#  create::  first save, which is what brings the row into being
#  update::  later saves
#  look_up:: looks up the project's targets on iNat
#  candidates:: the count region alone, for a page drawn while a count
#               was pending
#
#  Site admins only, which is how the issue's rollout gate is expressed:
#  a site admin creating the row is the approval, so there is no
#  separate approve step. Opening this to project admins waits until the
#  cycle has run for a while.
#
#  Only iNaturalist has anything to configure. MyCoPortal exchanges
#  files rather than answering queries (#5422), so its panel reports
#  holdings and nothing else.
module Projects
  class ExternalSitesController < ApplicationController
    before_action :login_required

    def index
      return unless find_project!

      render_index_view
    end

    def create
      return unless find_project!

      @site = @project.project_external_sites.new(
        site_params.merge(external_site: ExternalSite.inaturalist)
      )
      save_site
    end

    def update
      return unless find_project!
      return unless project_site_found?

      @site.assign_attributes(site_params)
      save_site
    end

    # The count region alone, as stored now, for a page drawn while a
    # count was still pending.
    def candidates
      return unless find_project!

      render(Views::Controllers::Projects::Candidates.new(
               candidates: candidates_for_region,
               project_site: project_sites[inat_site.id], frame: :answer
             ), layout: false)
    end

    # Looks up the project's targets on iNat, so an admin can see
    # which ones iNat does not know before turning alerts or imports on.
    def look_up
      return unless find_project!

      InatTargetLookupJob.perform_later(@project)
      flash_notice(:project_sites_looking_up_targets.t)
      redirect_to(project_external_sites_path(project_id: @project.id))
    end

    private

    def save_site
      return render_index_view_invalid unless resolve_remote_project
      return render_index_view_invalid unless @site.save

      InatTargetLookupJob.look_up_later(@project)
      # A saved change to the search leaves the stored count describing
      # the old one, which the row clears; this is what fills it again.
      InatCandidateCountJob.count_later(@site)
      flash_notice(:project_site_updated.t)
      redirect_to(project_external_sites_path(project_id: @project.id))
    end

    # What the admin typed is a project id, a slug, a URL or a name; MO
    # stores the id and the title it resolved to. A value that names no
    # single iNat project is refused rather than stored, since storing
    # the wrong one would import a stranger's observations. Returns the
    # row when the value resolved (or was cleared), nil when it did not.
    def resolve_remote_project
      typed = @site.remote_project_id.to_s.strip
      return clear_remote_project if typed.blank?
      return @site if typed == @site.remote_project_id_was &&
                      @site.remote_project_name.present?

      store_resolved_project(typed)
    end

    def clear_remote_project
      @site.assign_attributes(remote_project_id: nil,
                              remote_project_name: nil)
      @site
    end

    def store_resolved_project(typed)
      lookup = Inat::ProjectLookup.new(typed)
      found = lookup.resolve
      unless found
        flash_error(lookup.error.t(project: typed))
        return nil
      end

      @site.assign_attributes(remote_project_id: found.id,
                              remote_project_name: found.title)
      @site
    end

    def render_index_view(status: :ok, **render_opts)
      render(Views::Controllers::Projects::ExternalSites::Index.new(
               project: @project, project_sites: project_sites,
               sites: sites, candidates: candidates_for_region,
               user: @user
             ),
             status: status, **render_opts)
    end

    # The form posts back to the page it was rendered on, so a
    # validation failure has to answer non-2xx or Turbo Drive treats
    # the redisplay as a successful visit.
    def render_index_view_invalid(**)
      flash_object_errors(@site)
      render_index_view(**)
      self.status = :unprocessable_content
    end

    # iNaturalist first, since it is the only site MO can act on; the
    # rest by name.
    def sites
      name = ExternalSite::INATURALIST_NAME
      @sites ||= ExternalSite.order(:name).to_a.
                 partition { |site| site.name == name }.flatten
    end

    # The saved rows, plus the unsaved one the form draws on for a site
    # with no row yet. Keyed by site id. A project that constrains
    # anything starts out following those constraints, since that is
    # what makes a search of iNat selective.
    def project_sites
      @project_sites ||= build_project_sites
    end

    def build_project_sites
      rows = @project.project_external_sites.index_by(&:external_site_id)
      rows[inat_site.id] ||= @project.project_external_sites.new(
        external_site: inat_site
      )
      rows[@site.external_site_id] = @site if @site
      rows
    end

    def inat_site
      @inat_site ||= ExternalSite.inaturalist
    end

    # What the saved configuration would bring in, as stored when
    # iNat last answered. The page asks iNat nothing and starts no
    # lookups.
    def candidates_for_region
      Inat::CandidateCount.for(project_site: project_sites[inat_site.id])
    end

    def find_project!
      @project = Project.safe_find(params[:project_id].to_s) ||
                 flash_error_and_goto_index(Project, params[:project_id].to_s)
      return nil unless @project
      return nil unless project_admin?

      @project
    end

    def project_site_found?
      @site = @project.project_external_sites.find_by(id: params[:id])
      return true if @site

      flash_error(:runtime_object_not_found.t(
                    type: ProjectExternalSite.type_tag, id: params[:id]
                  ))
      redirect_to(project_external_sites_path(project_id: @project.id))
      false
    end

    # Project admins configure their project's iNaturalist settings
    # (#5853). A site admin used to be the gate, because an import of
    # unknown size was the worry; the cap on what enabling imports
    # commits a project to is that gate now, and it refuses the case the
    # permission was standing in for.
    def project_admin?
      return true if in_admin_mode? || @project.is_admin?(@user)

      flash_error(:permission_denied.t)
      redirect_to(project_path(@project.id))
      false
    end

    # Importing is not submitted: it follows the count the page
    # reports, so the form only carries the project to mirror.
    def site_params
      params.require(:project_external_site).
        permit(:remote_project_id)
    end
  end
end
