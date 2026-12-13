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

      render_actions(project_site)
      render(Form.new(project_site, project: @project,
                                    candidates: @candidates))
    end

    # Outside the settings form, not in it: each of these is a form
    # itself, and a form nested in another breaks the outer one. Above
    # it, so Save is the last thing in the panel rather than sitting
    # with buttons under it.
    def render_actions(project_site)
      div(class: "d-flex align-items-center flex-wrap mb-3") do
        render_import_button(project_site)
        render_refresh_button
        render_look_up_button
        render_search_link(project_site)
      end
    end

    # A site admin says whether a project may be imported from; its
    # admins are then the people who start one (#5416).
    def render_import_button(project_site)
      return unless project_site.importing?

      div(class: "mr-3") do
        Button(type: :get, name: :project_import_start.l,
               target: new_inat_import_path(project_site: project_site.id))
      end
    end

    # The page shows the number stored when iNaturalist last answered;
    # this asks again, and the job replaces the count where it sits.
    def render_refresh_button
      div(class: "mr-3") do
        Button(type: :post, name: :project_updates_refresh_count.l,
               target: refresh_count_project_updates_path(
                 project_id: @project.id
               ))
      end
    end

    def render_look_up_button
      return unless @candidates.incomplete?

      div(class: "mr-3", id: InatTargetLookupJob::LOOK_UP_BUTTON_ID) do
        Button(type: :post, name: :project_sites_look_up_targets.l,
               target: look_up_project_external_sites_path(
                 project_id: @project.id
               ))
      end
    end

    # What the count counted, as a page a person can open. A search
    # built from targets iNaturalist has not answered for yet would show
    # something narrower than the count means, so it waits for them.
    def render_search_link(project_site)
      return if @candidates.incomplete? || !@candidates.configured

      Link(type: :external, content: :project_updates_inat_search.l,
           path: ::Inat::ProjectSearch.new(project_site).url)
    end
  end
end
