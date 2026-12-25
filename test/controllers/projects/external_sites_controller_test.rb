# frozen_string_literal: true

require("test_helper")

module Projects
  # A project's relationship with each external site: what it already
  # holds from them, and what MO may do about iNaturalist (#5416).
  class ExternalSitesControllerTest < FunctionalTestCase
    include InatStubHelpers

    YOOP = { id: 303_327, title: "2026 NAMA Yoop" }.freeze

    setup do
      @controller = Projects::ExternalSitesController.new
      @project = projects(:eol_project)
      @inat = external_sites(:inaturalist)
    end

    def project_site
      ProjectExternalSite.find_by(project: @project, external_site: @inat)
    end

    def create_project_site(**args)
      ProjectExternalSite.create!(project: @project, external_site: @inat,
                                  **args)
    end

    def disabled_text
      :project_sites_imports_disabled.l(
        cap: Inat::Constants::IMPORT_CAP
      )
    end

    def stub_project_lookup(path, results)
      stub_request(:get, "#{Inat::Constants::API_BASE}/#{path}").
        with(headers: { "Accept" => "application/json",
                        "User-Agent" => user_agent }).
        to_return(status: 200, body: { results: results }.to_json)
    end

    # --- who may see it ----------------------------------------------

    # The cap on what enabling imports commits a project to is the gate
    # a site admin's permission used to be (#5853).
    def test_index_is_for_a_project_admin
      login("rolf")

      get(:index, params: { project_id: @project.id })

      assert_response(:success)
    end

    def test_index_is_not_for_a_member_who_is_not_an_admin
      login("katrina")

      get(:index, params: { project_id: @project.id })

      assert_redirected_to(project_path(@project.id))
      assert_flash_error
    end

    def test_index_is_for_a_site_admin
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      assert_response(:success)
      assert_select("form[data-turbo='true']")
    end

    # --- what it shows -----------------------------------------------

    def test_index_has_a_panel_per_external_site
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      ExternalSite.find_each do |site|
        assert_select("#project_site_#{site.id}", text: /#{site.name}/)
      end
    end

    # Only iNaturalist answers queries, so only its panel has a form.
    def test_only_inaturalist_offers_configuration
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      assert_select("#project_site_#{@inat.id} form")
      assert_select("#project_site_#{external_sites(:mycoportal).id} form",
                    count: 0)
      assert_select("#project_site_#{external_sites(:mycoportal).id}",
                    text: /MyCoPortal imports not yet implemented/)
    end

    def test_index_counts_what_the_project_already_holds
      obs = @project.observations.first
      # Not 12345: the imported_inat_obs fixture's import link holds
      # that remote id, and only one import exists per remote record.
      ExternalLink.create!(target: obs, external_site: @inat,
                           user: obs.user, external_id: "7654321",
                           relationship: :import)
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      holdings = @project.external_site_holdings(@inat)

      assert_equal(1, holdings.linked)
      assert_equal(1, holdings.imported)
      assert_select("#project_site_#{@inat.id}",
                    text: /#{holdings.observations} observations/)
    end

    def test_index_links_to_the_resolved_inat_project
      create_project_site(remote_project_id: "303327",
                          remote_project_name: "2026 NAMA Yoop")
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      assert_select(
        "a[href='#{Inat::Constants::SITE}/projects/303327']",
        text: "2026 NAMA Yoop"
      )
    end

    # A configured project gets one line saying what it would bring in,
    # below both shapes rather than beside either.
    def test_a_configured_project_says_what_it_would_bring_in
      project = projects(:rare_fungi_project)
      # The number is whatever iNat last answered, which the count job
      # stores; a render reads the row and asks iNat nothing.
      ProjectExternalSite.create!(project: project, external_site: @inat,
                                  candidate_count: 238,
                                  candidate_count_checked_at: Time.zone.now)
      stub_request(:get, inat_api_matcher("taxa")).
        to_return(status: 200, body: { results: [] }.to_json)
      stub_request(:get, inat_api_matcher("places")).
        to_return(status: 200, body: { results: [] }.to_json)
      save_inat_lookups(project)
      make_admin("dick")
      get(:index, params: { project_id: project.id })

      # `.t` curls the apostrophe in "project's", so match the part
      # that has none.
      assert_select("#project_site_#{@inat.id}",
                    text: /238 observations on iNat match/)
      assert_no_enqueued_jobs(only: InatTargetLookupJob)
    end

    # Neither shape set would search every fungus on iNat, which is no
    # number worth showing.
    def test_an_unconfigured_project_is_told_the_search_is_unbounded
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      assert_select("#project_site_#{@inat.id}",
                    text: /Too many observations to import/)
    end

    # Saved: the panel shows what the id resolved to, with the field
    # behind it for a clear to bring back.
    def test_a_saved_project_shows_as_a_link_with_the_field_hidden
      create_project_site(remote_project_id: "303327",
                          remote_project_name: "2026 NAMA Yoop")
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      assert_select("[data-controller='remote-project']") do
        assert_select("[data-remote-project-target='display']:not([hidden])")
        assert_select("[data-remote-project-target='entry'][hidden]")
        assert_select("input[data-remote-project-target='input']" \
                      "[value='303327']")
        # The site's clear convention: the circled red X, as an
        # anchor so the browser paints it no button box.
        assert_select("a.text-danger[data-action='remote-project" \
                      "#clear:prevent']")
      end
      label = css_select("[data-remote-project-target='display'] label").
              first&.text.to_s
      assert_includes(label, :project_sites_remote_project.l,
                      "The saved project should be labeled")
    end

    def test_an_unset_project_shows_the_field
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      assert_select("[data-remote-project-target='display'][hidden]")
      assert_select("[data-remote-project-target='entry']:not([hidden])")
      # The site's own help convention: a question-mark trigger beside
      # the label opening a collapsed block, not a title attribute.
      assert_select("a.info-collapse-trigger")
      assert_select("#project_external_site_remote_project_id_help")
    end

    # A count past the ceiling leaves imports off, and the page says
    # so rather than offering a box (#5853).
    def test_a_count_past_the_cap_leaves_imports_disabled
      over = Inat::Constants::IMPORT_CAP + 1
      create_project_site(remote_project_id: "303327",
                          remote_project_name: "2026 NAMA Yoop",
                          candidate_count: over,
                          candidate_count_checked_at: Time.zone.now)
      make_admin("dick")

      get(:index, params: { project_id: @project.id })

      assert_select("input[name=?]",
                    "project_external_site[importing]", count: 0)
      assert_select("#project_site_candidates p", text: disabled_text)
      assert_select("#project_site_candidates a",
                    text: :project_import_start.l, count: 0)
    end

    # Nothing counted yet reads the same way: the number is what
    # enables imports, and there is none.
    def test_no_count_yet_leaves_imports_disabled
      create_project_site(remote_project_id: "303327",
                          remote_project_name: "2026 NAMA Yoop")
      make_admin("dick")

      get(:index, params: { project_id: @project.id })

      assert_select("input[name=?]",
                    "project_external_site[importing]", count: 0)
      assert_select("#project_site_candidates p", text: disabled_text)
      assert_select("#project_site_candidates a",
                    text: :project_import_start.l, count: 0)
    end

    # A count that fits is the whole of the condition.
    # Under automatic importing the count is at or near zero
    # whenever anyone looks, so the three controls that act on it
    # go and the panel says where it stands (#5853).
    def test_automatic_importing_replaces_the_controls_with_a_switch
      site = create_project_site(remote_project_id: "303327",
                                 remote_project_name: "2026 NAMA Yoop")
      site.record_candidate_count(48)
      site.update!(auto_import: true)
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      assert_select("#project_site_candidates p",
                    text: :project_auto_import_on_state.l)
      assert_select("#project_site_candidates a",
                    text: :project_auto_import_turn_off.l)
      assert_select(
        "#project_site_candidates a[data-modal=?]",
        "modal_#{Views::Controllers::Projects::AutoImports::ConfirmOff::MODAL_ID}"
      )
      # A copy left on the page would show a stale count.
      assert_select("#project_site_candidates " \
                    "a[data-modal-toggle-always-fresh-value='true']")
      assert_select("#project_site_candidates a",
                    { text: :project_import_start.l, count: 0 })
      assert_select("#project_site_candidates button",
                    { text: :project_updates_refresh_count.l,
                      count: 0 })
      # Nothing is waiting to be imported, so the number and its
      # date have nothing to say.
      assert_select(
        "#project_site_candidates p",
        { text: :project_sites_candidates.l(count: 48), count: 0 }
      )
      assert_select("#project_site_candidates p.text-muted",
                    { count: 0 })
    end

    # What a project admin turning it off has to decide about.
    def test_the_panel_says_an_import_is_running
      site = create_project_site(remote_project_id: "303327",
                                 remote_project_name: "2026 NAMA Yoop")
      site.record_candidate_count(48)
      site.update!(auto_import: true)
      InatImport.create!(user: users(:dick), project_id: @project.id,
                         import_others: true, state: "Importing",
                         imported_count: 143)
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      assert_select("#project_site_candidates p",
                    text: :project_auto_import_on_state_running.l(
                      count: 143
                    ).as_displayed)
    end

    # A row the count leaves unable to import has nothing to turn
    # on, so the switch is not offered.
    def test_no_switch_without_a_count_that_fits
      create_project_site(remote_project_id: "303327",
                          remote_project_name: "2026 NAMA Yoop")
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      assert_select("#project_site_candidates a",
                    { text: :project_auto_import_turn_on.l,
                      count: 0 })
    end

    def test_a_count_under_the_cap_enables_imports
      site = create_project_site(remote_project_id: "303327",
                                 remote_project_name: "2026 NAMA Yoop")
      site.record_candidate_count(16)
      make_admin("dick")

      get(:index, params: { project_id: @project.id })

      assert(site.reload.importing?,
             "A count under the cap should turn importing on")
      assert_select("#project_site_candidates a",
                    text: :project_import_start.l)
      assert_select("#project_site_candidates p",
                    text: disabled_text, count: 0)
    end

    # Targets iNat does not know are named, not silently dropped.
    def test_unresolved_targets_are_listed
      project = projects(:rare_fungi_project)
      ProjectExternalSite.create!(project: project, external_site: @inat)
      stub_request(:get, inat_api_matcher("taxa")).
        to_return(status: 200, body: { results: [] }.to_json)
      stub_request(:get, inat_api_matcher("places")).
        to_return(status: 200, body: { results: [] }.to_json)
      save_inat_lookups(project)
      make_admin("dick")
      get(:index, params: { project_id: project.id })

      assert_select(
        "#project_site_candidates p",
        text: :project_sites_unresolved_names.l(
          targets: project.target_names.map(&:text_name).join("; ")
        )
      )
      assert_select("#project_site_candidates p",
                    text: /#{:project_sites_unresolved_locations.l}/)
      # Each one links to what MO holds for it (Joe, on PR 5877).
      project.target_locations.each do |location|
        assert_select(
          "#project_site_candidates a.location_link_#{location.id}",
          text: location.display_name(users(:dick))
        )
      end
    end

    # The page reports the saved lookups and starts none: a site admin
    # starts them with the button.
    def test_targets_with_no_saved_lookup_are_reported_not_looked_up
      project = projects(:rare_fungi_project)
      ProjectExternalSite.create!(project: project, external_site: @inat)
      make_admin("dick")
      get(:index, params: { project_id: project.id })

      assert_select("#inat_target_lookup_progress",
                    text: :project_sites_lookups_incomplete.l(
                      looked_up: 0,
                      total: project.target_names.size +
                             project.target_locations.size
                    ))
      unknown_names = :project_sites_unresolved_names.l(targets: "").strip
      lines = css_select("#project_site_candidates p").map(&:text)
      assert(lines.none? { |line| line.include?(unknown_names) },
             "Targets with no saved lookup are not unknown to iNat")
      look_up = look_up_project_external_sites_path(project_id: project.id)
      assert_select("##{InatTargetLookupJob::LOOK_UP_BUTTON_ID} " \
                    "form[action='#{look_up}']")
      assert_select("form form", count: 0)
      assert_no_enqueued_jobs(only: InatTargetLookupJob)
      assert_not_requested(:get, inat_api_matcher("taxa"))
    end

    def test_no_look_up_button_once_every_target_is_looked_up
      project = projects(:rare_fungi_project)
      ProjectExternalSite.create!(project: project, external_site: @inat)
      stub_request(:get, inat_api_matcher("taxa")).
        to_return(status: 200, body: { results: [] }.to_json)
      stub_request(:get, inat_api_matcher("places")).
        to_return(status: 200, body: { results: [] }.to_json)
      save_inat_lookups(project)
      make_admin("dick")
      get(:index, params: { project_id: project.id })

      assert_select("##{InatTargetLookupJob::LOOK_UP_BUTTON_ID}", count: 0)
      assert_select("#inat_target_lookup_progress", count: 0)
    end

    # --- looking up targets ------------------------------------------

    def test_look_up_queues_the_lookups
      make_admin("dick")
      post(:look_up, params: { project_id: @project.id })

      assert_enqueued_with(job: InatTargetLookupJob, args: [@project])
      assert_flash_success(:project_sites_looking_up_targets)
      assert_redirected_to(project_external_sites_path(project_id: @project.id))
    end

    # Looking the targets up is part of configuring the project, so it
    # goes with the rest of the tab (#5853).
    def test_look_up_is_for_a_project_admin
      login("rolf")

      post(:look_up, params: { project_id: @project.id })

      assert_redirected_to(
        project_external_sites_path(project_id: @project.id)
      )
    end

    def test_look_up_is_not_for_a_member_who_is_not_an_admin
      login("katrina")

      post(:look_up, params: { project_id: @project.id })

      assert_redirected_to(project_path(@project.id))
      assert_flash_error
    end

    # --- saving ------------------------------------------------------

    def test_create_resolves_and_saves_the_inat_project
      stub_project_lookup("projects/2026-nama-yoop", [YOOP])
      make_admin("dick")
      post(:create,
           params: { project_id: @project.id,
                     project_external_site: {
                       remote_project_id: "2026-nama-yoop"
                     } })

      assert_redirected_to(
        project_external_sites_path(project_id: @project.id)
      )
      assert_equal("303327", project_site.remote_project_id)
      assert_equal("2026 NAMA Yoop", project_site.remote_project_name)
      # The page shows a stored count, so a saved search queues the
      # job that fills it (#5729).
      assert_enqueued_with(job: InatCandidateCountJob,
                           args: [project_site])
    end

    # The page drawn right after a save can miss the broadcast of the
    # count the save queued, so while it is pending the region asks for
    # itself again once the page has loaded.
    def test_a_pending_count_fetches_the_region_after_the_page_loads
      create_project_site(remote_project_id: "303327",
                          remote_project_name: "2026 NAMA Yoop")
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      assert_select(
        "turbo-frame#project_site_candidates[src=?]",
        candidates_project_external_sites_path(project_id: @project.id)
      )
      assert_select("#project_site_candidates p",
                    text: :project_auto_import_counting.t.as_displayed)
    end

    def test_an_answered_count_draws_the_region_in_place
      create_project_site(remote_project_id: "303327",
                          remote_project_name: "2026 NAMA Yoop").
        record_candidate_count(48)
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      assert_select("div#project_site_candidates")
      assert_select("turbo-frame#project_site_candidates", count: 0)
    end

    # What the frame gets back: the region as stored now, with no src,
    # so it does not ask again.
    def test_the_region_alone_shows_the_stored_count
      create_project_site(remote_project_id: "303327",
                          remote_project_name: "2026 NAMA Yoop").
        record_candidate_count(1547)
      make_admin("dick")
      get(:candidates, params: { project_id: @project.id })

      assert_response(:success)
      assert_select("turbo-frame#project_site_candidates:not([src])")
      assert_select("#project_site_candidates p",
                    text: :project_sites_candidates.t(count: 1547).as_displayed)
    end

    def test_the_region_alone_is_for_project_admins
      create_project_site(remote_project_id: "303327")
      login("katrina")
      get(:candidates, params: { project_id: @project.id })

      assert_redirected_to(project_path(@project.id))
    end

    def test_create_rejects_a_value_naming_no_inat_project
      stub_project_lookup("projects/nope", [])
      stub_project_lookup("projects?q=nope&per_page=10", [])
      make_admin("dick")
      post(:create,
           params: { project_id: @project.id,
                     project_external_site: { remote_project_id: "nope" } })

      assert_flash_error
      assert_unprocessable
      assert_select("form[data-turbo='true']")
      assert_nil(project_site)
    end

    # The form does not carry importing, so a submitted one is dropped
    # rather than saved.
    def test_importing_cannot_be_submitted
      stub_project_lookup("projects/303327", [YOOP])
      make_admin("dick")
      post(:create,
           params: { project_id: @project.id,
                     project_external_site: {
                       remote_project_id: "303327", importing: "1"
                     } })

      assert_not(project_site.importing?,
                 "Only a count that fits turns importing on")
    end

    # An importing row reads the lookups, so saving it asks for
    # them. The count is what turned importing on.
    def test_saving_an_importing_row_queues_the_lookups
      existing = create_project_site(
        remote_project_id: "303327", remote_project_name: "2026 NAMA Yoop"
      )
      existing.record_candidate_count(16)
      assert(existing.importing?, "The count should turn it on")
      make_admin("dick")
      patch(:update,
            params: { project_id: @project.id, id: existing.id,
                      project_external_site: {
                        remote_project_id: "303327"
                      } })

      assert_enqueued_with(job: InatTargetLookupJob, args: [@project])
    end

    # A row with no source has nothing to look up or count, so
    # saving it asks iNat for neither.
    def test_saving_a_row_with_no_source_queues_nothing
      assert_empty(@project.target_names)
      assert_empty(@project.target_locations)
      existing = create_project_site
      make_admin("dick")
      patch(:update,
            params: { project_id: @project.id, id: existing.id,
                      project_external_site: { remote_project_id: "" } })

      assert_redirected_to(
        project_external_sites_path(project_id: @project.id)
      )
      assert_no_enqueued_jobs(only: InatTargetLookupJob)
    end

    def test_update_keeps_a_resolved_project_without_asking_inat_again
      existing = create_project_site(remote_project_id: "303327",
                                     remote_project_name: "2026 NAMA Yoop")
      make_admin("dick")
      patch(:update,
            params: { project_id: @project.id, id: existing.id,
                      project_external_site: { remote_project_id: "303327" } })

      assert_redirected_to(
        project_external_sites_path(project_id: @project.id)
      )
      existing.reload

      assert_equal("2026 NAMA Yoop", existing.remote_project_name)
    end

    def test_update_clears_the_inat_project
      existing = create_project_site(remote_project_id: "303327",
                                     remote_project_name: "2026 NAMA Yoop")
      make_admin("dick")
      patch(:update,
            params: { project_id: @project.id, id: existing.id,
                      project_external_site: { remote_project_id: "" } })
      existing.reload

      assert_nil(existing.remote_project_id)
      assert_nil(existing.remote_project_name)
    end

    # Clearing the iNaturalist project of a project that constrains
    # nothing leaves no search, so importing goes off with it rather
    # than the save being refused for having no source (Joe, on PR
    # 5877).
    def test_update_clears_the_inat_project_of_an_importing_row
      assert_empty(@project.target_names)
      assert_empty(@project.target_locations)
      existing = create_project_site(remote_project_id: "303327",
                                     remote_project_name: "2026 NAMA Yoop")
      existing.record_candidate_count(16)

      assert(existing.importing?, "The count should turn it on")

      make_admin("dick")
      patch(:update,
            params: { project_id: @project.id, id: existing.id,
                      project_external_site: { remote_project_id: "" } })

      assert_redirected_to(
        project_external_sites_path(project_id: @project.id)
      )
      existing.reload

      assert_nil(existing.remote_project_id)
      assert_not(existing.importing?,
                 "Nothing to search is nothing to import")
      assert_nil(existing.candidate_count)
    end

    # A search with nothing to narrow it has no number to ask for and
    # nothing to import, so the panel offers neither.
    def test_an_unbounded_search_offers_no_actions
      assert_empty(@project.target_names)
      assert_empty(@project.target_locations)
      create_project_site
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      assert_select("#project_site_candidates",
                    text: /#{:project_sites_unbounded.l}/)
      assert_select(
        "#project_site_candidates form[action=?]",
        refresh_count_project_updates_path(project_id: @project.id),
        count: 0
      )
      assert_select("#project_site_candidates a",
                    { text: :project_import_start.l, count: 0 })
      assert_select("#project_site_candidates a",
                    { text: :project_auto_import_turn_on.l, count: 0 })
    end

    def test_a_row_of_another_project_is_not_found
      other = ProjectExternalSite.create!(project: projects(:bolete_project),
                                          external_site: @inat)
      make_admin("dick")
      patch(:update,
            params: { project_id: @project.id, id: other.id,
                      project_external_site: { importing: "1" } })

      # The row is what was not found here, not the project.
      assert_flash_error(:runtime_object_not_found,
                         type: :project_external_site, id: other.id)
      assert_not(other.reload.importing?)
    end
  end
end
