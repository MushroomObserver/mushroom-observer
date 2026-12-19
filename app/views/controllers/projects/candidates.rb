# frozen_string_literal: true

# What the saved configuration would bring in, below both source shapes
# -- the number answers to the two together, and follows what is stored
# rather than what is on screen, which is what the wording says.
#
# A separate view so a landing count or a finished lookup can replace
# the lot: the number, what it leaves the row able to do, and the
# buttons that do it. Which buttons those are follows the count, and
# whether imports arrive unattended, so they sit in here rather than
# around it (#5853).
module Views::Controllers::Projects
  class Candidates < Views::Base
    # What InatCandidateCountJob replaces when iNat answers.
    REGION_ID = "project_site_candidates"
    # Where Refresh Count says it is asking. Inside the region, so the
    # count landing replaces the message along with everything else.
    STATUS_ID = "project_site_candidates_status"

    prop :candidates, ::Inat::CandidateCount::Candidates
    prop :project_site, _Nilable(::ProjectExternalSite), default: nil
    # The page drawn right after a save can miss the broadcast of the
    # count that save queued, since the job may answer before the page
    # is listening. :fetch draws a pending region as a frame that asks
    # for the region again once the page has loaded, and :answer is the
    # frame that request gets back.
    prop :frame, _Union(:none, :fetch, :answer), default: :none

    def view_template
      render_region do
        render_count
        div(id: STATUS_ID)
        render_progress
        render_unresolved(:project_sites_unresolved_names,
                          @candidates.unresolved_names)
        render_unresolved_locations
        render_actions
        render_imports_disabled
        render_auto_import_state
      end
    end

    private

    def render_region(&block)
      case @frame
      when :answer then turbo_frame_tag(REGION_ID, &block)
      when :fetch
        return div(id: REGION_ID, &block) unless count_pending?

        turbo_frame_tag(REGION_ID, src: region_path, &block)
      else div(id: REGION_ID, &block)
      end
    end

    def count_pending?
      @project_site&.candidate_count_pending? || false
    end

    def region_path
      candidates_project_external_sites_path(
        project_id: @project_site.project_id
      )
    end

    # The number answers how many are waiting to be imported, which
    # a project someone imports by hand asks and one importing
    # automatically does not: nothing waits.
    def render_count
      return if auto_importing?

      text = candidates_text
      p(class: "mt-2") { text } if text
      render_checked_at
    end

    # Nobody chooses whether a row imports: a count that is known
    # and fits turns it on. With it on, the import button says so by
    # being there, so only the other case needs words.
    def render_imports_disabled
      return if importing? || auto_importing?

      p(class: "mt-2") do
        :project_sites_imports_disabled.t(cap: cap)
      end
    end

    def importing?
      @project_site&.importing? || false
    end

    def auto_importing?
      @project_site&.auto_import? || false
    end

    # The switch, and what it leaves the panel saying. Offered where
    # there is something to import from: a row the count leaves
    # unable to import has nothing to turn on.
    def render_auto_import_state
      return if @project_site.nil?
      return unless auto_importing? || offer_turning_on?

      div(class: "mt-3") do
        p { auto_import_sentence }
        render_auto_import_toggle
      end
    end

    # A search with nothing to narrow it has nothing to import
    # unattended, whatever the row's stored flag says. One already
    # importing unattended keeps the switch either way, since that is
    # what turns it off.
    def offer_turning_on?
      importing? && @candidates.configured
    end

    def auto_import_sentence
      return :project_auto_import_off_state.t unless auto_importing?
      return :project_auto_import_on_state.t unless running_import

      :project_auto_import_on_state_running.t(
        count: running_import.imported_count.to_i
      )
    end

    def render_auto_import_toggle
      if auto_importing?
        render_toggle(:project_auto_import_turn_off.l,
                      confirm_off_project_auto_import_path(
                        project_id: @project_site.project_id
                      ),
                      Views::Controllers::Projects::AutoImports::
                        ConfirmOff::MODAL_ID)
      else
        render_toggle(:project_auto_import_turn_on.l,
                      confirm_on_project_auto_import_path(
                        project_id: @project_site.project_id
                      ),
                      Views::Controllers::Projects::AutoImports::
                        ConfirmOn::MODAL_ID)
      end
    end

    # Fetched on every open: a copy left on the page from an earlier
    # open would show a stale count.
    def render_toggle(name, target, modal_id)
      Button(type: :modal, name: name, target: target,
             modal_id: modal_id,
             data: { modal_toggle_always_fresh_value: true })
    end

    # What a project admin turning it off has to decide about.
    def running_import
      return @running_import if defined?(@running_import)

      @running_import =
        InatImport.automatic_for(@project_site.project_id).running.first
    end

    # Outside the settings form: each of the two buttons is a form
    # itself, and a form nested in another breaks the outer one.
    #
    # A search with nothing to narrow it offers none of them: there is
    # no number to ask for and nothing an import should bring in. The
    # panel says so above, and the settings form is how to answer it.
    def render_actions
      return if @project_site.nil? || auto_importing?
      return unless @candidates.configured

      div(class: "d-flex align-items-center flex-wrap mt-3") do
        render_import_button
        render_count_button
        render_look_up_button
        render_search_link
      end
    end

    # A count that fits is what offers an import, so the button
    # comes and goes with the count rather than with a reload.
    def render_import_button
      return unless importing?

      div(class: "mr-3") do
        Button(type: :get, name: :project_import_start.l,
               target: new_inat_import_path(
                 project_site: @project_site.id
               ))
      end
    end

    # The page shows the number stored when iNaturalist last
    # answered; this asks again, and the job replaces this region.
    def render_count_button
      div(class: "mr-3") do
        Button(type: :post, name: :project_updates_refresh_count.l,
               target: refresh_count_project_updates_path(
                 project_id: @project_site.project_id
               ))
      end
    end

    def render_look_up_button
      return unless @candidates.incomplete?

      div(class: "mr-3", id: InatTargetLookupJob::LOOK_UP_BUTTON_ID) do
        Button(type: :post, name: :project_sites_look_up_targets.l,
               target: look_up_project_external_sites_path(
                 project_id: @project_site.project_id
               ))
      end
    end

    # What the count counted, as a page a person can open. A search
    # built from targets iNaturalist has not answered for yet would
    # show something narrower than the count means, so it waits.
    def render_search_link
      return if @candidates.incomplete? || !@candidates.configured

      Link(type: :external, content: :project_updates_inat_search.l,
           path: ::Inat::ProjectSearch.new(@project_site).web_url)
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
      return :project_auto_import_counting.t if count_pending?
      return :project_sites_count_never_checked.t unless @candidates.checked_at

      :project_sites_count_checked.t(time: @candidates.checked_at.web_time)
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

    # Each location links to what MO holds for it, so a project admin
    # can read the target iNaturalist did not know.
    def render_unresolved_locations
      names = @candidates.unresolved_locations
      return if names.blank?

      p(class: "mt-2") do
        plain(:project_sites_unresolved_locations.l)
        whitespace
        render_unresolved_location_links(names)
      end
    end

    def render_unresolved_location_links(names)
      names.each_with_index do |name, index|
        plain("; ") if index.positive?
        render_unresolved_location(name)
      end
    end

    # The mapper reports a target location by its name, which is what
    # the project's own targets answer for.
    def render_unresolved_location(name)
      location = target_locations_by_name[name]
      return plain(name) unless location

      Link(type: :object, object: location,
           name: location.display_name(current_user))
    end

    def target_locations_by_name
      @target_locations_by_name ||=
        @project_site.project.target_locations.index_by(&:name)
    end
  end
end
