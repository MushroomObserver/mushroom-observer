# frozen_string_literal: true

# What a project's admins need for the iNaturalist side of this page,
# in one panel (#5852): which iNaturalist project the import mirrors,
# how many observations it would bring in, and the three things an
# admin does about it -- start an import, ask iNaturalist for the count
# again, or go look at the observations there.
#
# The iNaturalist project is a read of the row a site admin configured
# on the External Sites tab, which project admins cannot open, so this
# is the only place they can see what the count counts.
#
# The number is the one stored when iNat last answered, which is what
# the line under it says; Refresh Count asks again.
module Views::Controllers::Projects::Updates
  class InatPanel < Views::Base
    prop :project, ::Project
    prop :project_site, ::ProjectExternalSite
    prop :candidates, ::Inat::CandidateCount::Candidates

    def view_template
      Panel(class: "mb-3") do |panel|
        panel.with_heading { render_heading }
        panel.with_body { render_body }
      end
    end

    private

    def render_heading
      strong { plain(@project_site.external_site.name) }
    end

    def render_body
      turbo_stream_from(InatCandidateCountJob.stream(@project))
      # A separate stream, which the lookup job ticks the progress
      # line on and replaces the region below on when it finishes.
      turbo_stream_from(InatTargetLookupJob.stream(@project))
      render_remote_project
      render(Views::Controllers::Projects::Candidates.new(
               candidates: @candidates,
               import_limit: @project_site.import_limit
             ))
      render_actions
    end

    # Blank when the import narrows by the project's constraints
    # instead of mirroring an iNaturalist project.
    def render_remote_project
      return if @project_site.remote_project_id.blank?

      div(class: "mb-2") do
        plain(append_colon(:project_sites_remote_project.l))
        Link(type: :external,
             content: remote_project_label,
             path: @project_site.remote_url)
      end
    end

    def remote_project_label
      @project_site.remote_project_name.presence ||
        @project_site.remote_project_id
    end

    def render_actions
      div(class: "d-flex align-items-center flex-wrap mt-2") do
        render_import_button
        render_refresh_button
        render_search_link
      end
    end

    # A site admin says whether a project may be imported from; its
    # admins are then the people who start one (#5416).
    def render_import_button
      div(class: "mr-3") do
        Button(
          type: :get,
          name: :project_import_start.l,
          target: new_inat_import_path(project_site: @project_site.id)
        )
      end
    end

    def render_refresh_button
      div(class: "mr-3") do
        Button(
          type: :post,
          name: :project_updates_refresh_count.l,
          target: refresh_count_project_updates_path(
            project_id: @project.id
          )
        )
      end
    end

    # What the count counted, as a page a person can open. A search
    # built from targets iNat has not answered for yet would show
    # something narrower than the count means, so it waits for them.
    def render_search_link
      return if @candidates.incomplete? || !@candidates.configured

      Link(
        type: :external,
        content: :project_updates_inat_search.l,
        path: ::Inat::ProjectSearch.new(@project_site).url
      )
    end
  end
end
