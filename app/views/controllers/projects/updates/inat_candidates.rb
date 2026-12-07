# frozen_string_literal: true

# How many iNat observations an import would bring in, beside the
# button that starts one (#5729). The same count a site admin reads on
# the External Sites tab, where the search is configured; this is where
# the project admins who start imports can read it.
#
# The number is the one stored when iNat last answered, which is what
# the line under it says; Refresh Count asks again.
module Views::Controllers::Projects::Updates
  class InatCandidates < Views::Base
    prop :project, ::Project
    prop :project_site, ::ProjectExternalSite
    prop :candidates, ::Inat::CandidateCount::Candidates

    def view_template
      # Every state's first line carries a top margin already, and the
      # Add All button below needs the gap the toolbar row used to
      # give it.
      div(class: "mb-3") do
        turbo_stream_from(InatCandidateCountJob.stream(@project))
        # A separate stream, which the lookup job ticks the progress
        # line on and replaces the region below on when it finishes.
        turbo_stream_from(InatTargetLookupJob.stream(@project))
        render(Views::Controllers::Projects::Candidates.new(
                 candidates: @candidates,
                 import_limit: @project_site.import_limit
               ))
        render_footer
      end
    end

    private

    def render_footer
      div(class: "d-flex align-items-center mt-2") do
        render_refresh_button
        render_search_link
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
