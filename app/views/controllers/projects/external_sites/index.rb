# frozen_string_literal: true

# The External Sites sub-tab of the project Admin tab (#5416): one panel
# per external site, each saying what the project already holds from
# that site, and, where MO can act on it, how.
module Views::Controllers::Projects::ExternalSites
  class Index < Views::FullPageBase
    prop :project, ::Project
    prop :sites, _Array(::ExternalSite)
    prop :project_sites, Hash
    prop :candidates, ::Inat::CandidateCount::Candidates
    prop :user, ::User

    def view_template
      add_project_banner(@project)
      add_page_title(:project_sites_title.l)
      container_class(:wide)
      turbo_stream_from(InatTargetLookupJob.stream(@project))
      turbo_stream_from(InatCandidateCountJob.stream(@project))

      @sites.each { |site| render_site_panel(site) }
    end

    private

    def render_site_panel(site)
      Panel(class: "mt-3",
            id: "project_site_#{site.id}") do |panel|
        panel.with_heading { strong { plain(site.name) } }
        panel.with_body do
          render_holdings(site)
          render_configuration(site)
        end
      end
    end

    def render_holdings(site)
      holdings = @project.external_site_holdings(site)
      p do
        :project_sites_holdings.t(linked: holdings.linked,
                                  observations: holdings.observations,
                                  site: site.name,
                                  imported: holdings.imported)
      end
    end

    # Only iNaturalist answers queries, so it is the only site with
    # anything to configure; MyCoPortal exchanges files (#5422).
    def render_configuration(site)
      project_site = @project_sites[site.id]
      unless project_site
        return p { :project_sites_imports_not_implemented.t(site: site.name) }
      end

      render(Form.new(project_site, project: @project))
      render_candidates_region(project_site)
    end

    # The count, and the buttons that answer to it, in one region a
    # landing count replaces whole.
    def render_candidates_region(project_site)
      render(Views::Controllers::Projects::Candidates.new(
               candidates: @candidates, project_site: project_site,
               frame: :fetch
             ))
    end
  end
end
