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

    def stub_project_lookup(path, results)
      stub_request(:get, "#{Inat::Constants::API_BASE}/#{path}").
        with(headers: { "Accept" => "application/json",
                        "User-Agent" => user_agent }).
        to_return(status: 200, body: { results: results }.to_json)
    end

    # --- who may see it ----------------------------------------------

    def test_index_is_not_for_a_project_admin
      # rolf is an admin of the EOL project, but not in admin mode.
      login("rolf")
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

    # A project that constrains nothing has nothing to follow, so it is
    # told why rather than given a checkbox that would do nothing.
    def test_a_project_without_constraints_is_told_so
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      assert_select("#project_site_#{@inat.id}",
                    text: /No project constraints/)
      assert_select("input[name='project_external_site[use_constraints]']",
                    count: 0)
    end

    # A configured project gets one line saying what it would bring in,
    # below both shapes rather than beside either.
    def test_a_configured_project_says_what_it_would_bring_in
      project = projects(:rare_fungi_project)
      # The number is whatever iNat last answered, which the count job
      # stores; a render reads the row and asks iNat nothing.
      ProjectExternalSite.create!(project: project, external_site: @inat,
                                  use_constraints: true,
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

    # A count over the ceiling gets said so, since importing would stop
    # there.
    def test_a_count_over_the_import_limit_says_so
      create_project_site(remote_project_id: "303327",
                          remote_project_name: "2026 NAMA Yoop",
                          import_limit: 100, candidate_count: 238,
                          candidate_count_checked_at: Time.zone.now)
      make_admin("dick")
      get(:index, params: { project_id: @project.id })

      assert_select("#project_site_#{@inat.id}",
                    text: /more than this project.s import limit of 100/)
    end

    # Targets iNat does not know are named, not silently dropped.
    def test_unresolved_targets_are_listed
      project = projects(:rare_fungi_project)
      ProjectExternalSite.create!(project: project, external_site: @inat,
                                  use_constraints: true)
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
          targets: project.target_names.map(&:text_name).join(", ")
        )
      )
      assert_select(
        "#project_site_candidates p",
        text: :project_sites_unresolved_locations.l(
          targets: project.target_locations.map(&:name).join(", ")
        )
      )
    end

    # The page reports the saved lookups and starts none: a site admin
    # starts them with the button.
    def test_targets_with_no_saved_lookup_are_reported_not_looked_up
      project = projects(:rare_fungi_project)
      ProjectExternalSite.create!(project: project, external_site: @inat,
                                  use_constraints: true)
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
      ProjectExternalSite.create!(project: project, external_site: @inat,
                                  use_constraints: true)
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

    def test_look_up_is_not_for_a_project_admin
      login("rolf")
      post(:look_up, params: { project_id: @project.id })

      assert_no_enqueued_jobs(only: InatTargetLookupJob)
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

    def test_create_refuses_to_import_without_a_source
      make_admin("dick")
      post(:create,
           params: { project_id: @project.id,
                     project_external_site: { importing: "1" } })

      assert_flash_error
      assert_unprocessable
      assert_nil(project_site)
    end

    # Turning imports or alerts on is when the lookups are wanted.
    def test_saving_with_imports_on_queues_the_lookups
      existing = create_project_site(remote_project_id: "303327",
                                     remote_project_name: "2026 NAMA Yoop")
      make_admin("dick")
      patch(:update,
            params: { project_id: @project.id, id: existing.id,
                      project_external_site: { importing: "1" } })

      assert(existing.reload.importing?, "Imports should be saved as on")
      assert_enqueued_with(job: InatTargetLookupJob, args: [@project])
    end

    def test_saving_with_imports_and_alerts_off_queues_nothing
      existing = create_project_site(remote_project_id: "303327",
                                     remote_project_name: "2026 NAMA Yoop")
      make_admin("dick")
      patch(:update,
            params: { project_id: @project.id, id: existing.id,
                      project_external_site: { importing: "0",
                                               alerting: "0" } })

      assert_redirected_to(project_external_sites_path(project_id: @project.id))
      assert_no_enqueued_jobs(only: InatTargetLookupJob)
    end

    def test_update_keeps_a_resolved_project_without_asking_inat_again
      existing = create_project_site(remote_project_id: "303327",
                                     remote_project_name: "2026 NAMA Yoop")
      make_admin("dick")
      patch(:update,
            params: { project_id: @project.id, id: existing.id,
                      project_external_site: { remote_project_id: "303327",
                                               use_constraints: "1" } })

      assert_redirected_to(
        project_external_sites_path(project_id: @project.id)
      )
      existing.reload

      assert(existing.use_constraints?)
      assert_equal("2026 NAMA Yoop", existing.remote_project_name)
    end

    # The checkbox the ten-minute cycle reads, saved through the form
    # rather than set on the row: nothing else puts a Project into the
    # cycle.
    def test_a_site_admin_turns_automatic_importing_on
      existing = create_project_site(remote_project_id: "303327",
                                     remote_project_name: "2026 NAMA Yoop",
                                     use_constraints: true, importing: true)
      make_admin("dick")
      patch(:update,
            params: { project_id: @project.id, id: existing.id,
                      project_external_site: { remote_project_id: "303327",
                                               use_constraints: "1",
                                               importing: "1",
                                               auto_import: "1" } })

      assert_redirected_to(
        project_external_sites_path(project_id: @project.id)
      )
      assert(existing.reload.auto_import?)
      assert_equal([existing], ProjectExternalSite.auto_importing.to_a)
    end

    # Unchecking it takes the Project back out of the cycle.
    def test_a_site_admin_turns_automatic_importing_off
      existing = create_project_site(remote_project_id: "303327",
                                     remote_project_name: "2026 NAMA Yoop",
                                     use_constraints: true, importing: true,
                                     auto_import: true)
      make_admin("dick")
      patch(:update,
            params: { project_id: @project.id, id: existing.id,
                      project_external_site: { remote_project_id: "303327",
                                               use_constraints: "1",
                                               importing: "1",
                                               auto_import: "0" } })

      assert_not(existing.reload.auto_import?)
    end

    # Automatic importing with imports off is refused, and the row keeps
    # the settings it had.
    def test_automatic_importing_without_imports_is_refused
      existing = create_project_site(remote_project_id: "303327",
                                     remote_project_name: "2026 NAMA Yoop",
                                     use_constraints: true)
      make_admin("dick")
      patch(:update,
            params: { project_id: @project.id, id: existing.id,
                      project_external_site: { remote_project_id: "303327",
                                               use_constraints: "1",
                                               importing: "0",
                                               auto_import: "1" } })

      assert_not(existing.reload.auto_import?)
      assert_flash_error
    end

    def test_update_clears_the_inat_project
      existing = create_project_site(remote_project_id: "303327",
                                     remote_project_name: "2026 NAMA Yoop",
                                     use_constraints: true)
      make_admin("dick")
      patch(:update,
            params: { project_id: @project.id, id: existing.id,
                      project_external_site: { remote_project_id: "",
                                               use_constraints: "1" } })
      existing.reload

      assert_nil(existing.remote_project_id)
      assert_nil(existing.remote_project_name)
    end

    def test_a_site_admin_sets_the_ceiling
      existing = create_project_site(use_constraints: true)
      make_admin("dick")
      patch(:update,
            params: { project_id: @project.id, id: existing.id,
                      project_external_site: { import_limit: "500" } })

      assert_equal(500, existing.reload.import_limit)
    end

    def test_a_row_of_another_project_is_not_found
      other = ProjectExternalSite.create!(project: projects(:bolete_project),
                                          external_site: @inat,
                                          use_constraints: true)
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
