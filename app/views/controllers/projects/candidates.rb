# frozen_string_literal: true

# What the saved configuration would bring in, below both source shapes
# -- the number answers to the two together, and follows what is stored
# rather than what is on screen, which is what the wording says.
#
# A separate view so InatTargetLookupJob can replace it on the page once
# every target is looked up. Shared by the External Sites tab, where a
# site admin configures the search, and the Updates tab, where a project
# admin starts the import.
module Views::Controllers::Projects
  class Candidates < Views::Base
    # What InatCandidateCountJob replaces when iNat answers.
    REGION_ID = "project_site_candidates"

    prop :candidates, ::Inat::CandidateCount::Candidates
    prop :importing, _Boolean, default: false

    def view_template
      div(id: REGION_ID) do
        text = candidates_text
        p(class: "mt-2") { text } if text
        render_checked_at
        render_over_limit
        render_progress
        render_unresolved(:project_sites_unresolved_names,
                          @candidates.unresolved_names)
        render_unresolved(:project_sites_unresolved_locations,
                          @candidates.unresolved_locations)
        render_import_state
      end
    end

    private

    # Nobody chooses this: a count that is known and fits turns
    # importing on. It sits in this region so a count landing
    # replaces the statement along with the number it rests on.
    def render_import_state
      p(class: "mt-2") do
        if @importing
          :project_sites_imports_enabled.t
        else
          :project_sites_imports_disabled.t(
            cap: ::Inat::Constants::IMPORT_CAP
          )
        end
      end
    end

    def candidates_text
      return :project_sites_unbounded.t unless @candidates.configured
      return nil unless @candidates.total

      :project_sites_candidates.t(count: @candidates.total)
    end

    # The number is stored, so it is only as good as its date. A search
    # still waiting on a target lookup has no number to date, and the
    # progress line below says so instead.
    def render_checked_at
      return unless @candidates.configured
      return if @candidates.incomplete?

      p(class: "mt-2 text-muted") { checked_at_text }
    end

    def cap
      ::Inat::Constants::IMPORT_CAP
    end

    def checked_at_text
      return :project_sites_count_never_checked.t unless @candidates.checked_at

      :project_sites_count_checked.t(time: @candidates.checked_at.web_time)
    end

    def render_over_limit
      return unless @candidates.total.to_i > cap

      p(class: "mt-2") do
        :project_sites_over_limit.t(limit: cap)
      end
    end

    def render_progress
      return unless @candidates.incomplete?

      render(Views::Controllers::Projects::LookupProgress.new(
               looked_up: @candidates.looked_up,
               total: @candidates.targets
             ))
    end

    # A target iNat does not know is left out of the search rather than
    # guessed at, which is worth saying: it is why a count can be larger
    # than the project means.
    # Semicolons: a Location name carries commas inside it, so a
    # comma-joined list of them cannot be read.
    def render_unresolved(tag, targets)
      return if targets.blank?

      p(class: "mt-2") { tag.t(targets: targets.join("; ")) }
    end
  end
end
