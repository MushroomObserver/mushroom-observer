# frozen_string_literal: true

require("test_helper")

module Projects
  class UpdatesControllerTest < FunctionalTestCase
    include InatStubHelpers

    def setup
      super
      @project = projects(:rare_fungi_project)
      # An observation matching a target name AND target location
      @matching_obs = observations(:agaricus_campestris_obs)
      login("rolf")
    end

    def test_index_as_admin
      get(:index, params: { project_id: @project.id })

      assert_response(:success)
      # GET forms aren't Turbo-safe by default either (see
      # .claude/rules/turbo_submit_forms.md).
      assert_select("form.show-excluded-form[data-turbo='false']")
    end

    def test_index_with_pagination
      burbank = locations(:burbank)
      name = names(:coprinus_comatus)
      2.times do
        Observation.create!(name: name, user: users(:rolf),
                            location: burbank, when: Time.zone.now)
      end
      users(:rolf).update!(layout_count: 1)

      get(:index, params: { project_id: @project.id })

      assert_response(:success)
    end

    def test_index_as_non_admin
      login("mary")

      get(:index, params: { project_id: @project.id })

      assert_redirected_to(project_path(@project))
    end

    def test_index_default_hides_excluded
      @project.exclude_observation(@matching_obs)

      get(:index, params: { project_id: @project.id })

      assert_response(:success)
      assert_not_includes(assigns_grid_observations, @matching_obs)
    end

    def test_index_show_excluded
      @project.exclude_observation(@matching_obs)

      get(:index, params: { project_id: @project.id,
                            show_excluded: "1" })

      assert_response(:success)
    end

    def test_add_observation
      assert_not_includes(@project.observations, @matching_obs)

      post(:add_observation,
           params: { project_id: @project.id,
                     id: @matching_obs.id })

      assert_includes(@project.observations.reload, @matching_obs)
    end

    def test_add_observation_un_excludes
      @project.exclude_observation(@matching_obs)
      assert_includes(@project.excluded_observations, @matching_obs)

      post(:add_observation,
           params: { project_id: @project.id,
                     id: @matching_obs.id })

      assert_not_includes(@project.excluded_observations.reload, @matching_obs)
      assert_includes(@project.observations.reload, @matching_obs)
    end

    def test_exclude_observation
      post(:exclude_observation,
           params: { project_id: @project.id,
                     id: @matching_obs.id })

      assert_includes(@project.excluded_observations.reload, @matching_obs)
    end

    def test_exclude_observation_from_project
      @project.add_observation(@matching_obs)

      post(:exclude_observation,
           params: { project_id: @project.id,
                     id: @matching_obs.id })

      assert_not_includes(@project.observations.reload, @matching_obs)
      assert_includes(@project.excluded_observations.reload, @matching_obs)
    end

    def test_add_observation_turbo_stream
      post(:add_observation,
           params: { project_id: @project.id,
                     id: @matching_obs.id },
           as: :turbo_stream)

      assert_response(:success)
      assert_includes(@project.observations.reload, @matching_obs)
      assert_select("turbo-stream[action='remove']")
      assert_select("turbo-stream[action='update']")
    end

    def test_exclude_observation_turbo_stream
      post(:exclude_observation,
           params: { project_id: @project.id,
                     id: @matching_obs.id },
           as: :turbo_stream)

      assert_response(:success)
      assert_includes(@project.excluded_observations.reload, @matching_obs)
      assert_select("turbo-stream[action='remove']")
      assert_select("turbo-stream[action='update']")
    end

    def test_exclude_observation_not_found
      post(:exclude_observation,
           params: { project_id: @project.id,
                     id: 999_999 })

      assert_response(:not_found)
    end

    def test_add_all
      count = @project.new_candidate_observations.count

      post(:add_all, params: { project_id: @project.id })

      assert_redirected_to(
        project_updates_path(project_id: @project.id,
                             show_excluded: false)
      )
      assert_flash(:project_updates_added_all, count: count)
    end

    # The list shows one member per occurrence; Add All takes the hidden
    # members too.
    def test_add_all_includes_hidden_occurrence_members
      primary, member = occurrence_of_two_candidates

      post(:add_all, params: { project_id: @project.id })

      observations = @project.observations.reload
      assert_includes(observations, primary)
      assert_includes(observations, member)
    end

    def test_add_observation_brings_its_occurrence_candidates
      primary, member = occurrence_of_two_candidates

      post(:add_observation,
           params: { project_id: @project.id, id: primary.id })

      assert_includes(@project.observations.reload, member)
    end

    def test_add_all_with_show_excluded
      @project.exclude_observation(@matching_obs)

      post(:add_all,
           params: { project_id: @project.id,
                     show_excluded: "1" })

      assert_includes(@project.observations.reload, @matching_obs)
      assert_not_includes(@project.excluded_observations.reload, @matching_obs)
    end

    def test_add_observation_not_found
      post(:add_observation,
           params: { project_id: @project.id,
                     id: 999_999 })

      assert_response(:not_found)
    end

    # Nothing listed is nothing to add.
    def test_add_all_is_offered_only_when_something_matches
      get(:index, params: { project_id: @project.id })

      assert_select("form[action^=?]",
                    add_all_project_updates_path(project_id: @project.id))

      @project.add_observation(@matching_obs)
      get(:index, params: { project_id: @project.id })

      assert_select("form[action^=?]",
                    add_all_project_updates_path(project_id: @project.id),
                    count: 0)
    end

    # A site admin says a project may be imported from; its admins are
    # then the people who start one (#5416). This page is where
    # observations are added to the project, so it is where fetching
    # more of them from elsewhere belongs.
    def test_an_importing_project_offers_a_link_to_the_import
      site = ProjectExternalSite.create!(
        project: @project, external_site: external_sites(:inaturalist),
        importing: true
      )

      get(:index, params: { project_id: @project.id })

      assert_select("a[href=?]",
                    new_inat_import_path(project_site: site.id))
    end

    # The iNaturalist row is a site admin's to configure and project
    # admins cannot open that tab, so the panel is the only place they
    # see which iNaturalist project the count counts (#5852).
    def test_the_inat_panel_names_the_project_it_mirrors
      site = inat_import_site(remote_project_id: "303327",
                              remote_project_name: "2026 NAMA Yoop")

      get(:index, params: { project_id: @project.id })

      assert_select(".panel a[href=?]", site.remote_url,
                    text: "2026 NAMA Yoop")
      assert_select(".panel", text: /#{:project_sites_remote_project.l}/)
    end

    # An import narrowing by the project's constraints mirrors no
    # iNaturalist project, so there is none to name.
    def test_no_remote_project_names_none
      inat_import_site

      get(:index, params: { project_id: @project.id })

      assert_select(".panel")
      assert_select(".panel", text: /#{:project_sites_remote_project.l}/,
                              count: 0)
    end

    # Everything the iNaturalist side offers sits in the panel, so a
    # project admin reads one place rather than three.
    def test_the_panel_holds_the_import_button_and_the_refresh
      site = inat_import_site

      get(:index, params: { project_id: @project.id })

      assert_select(".panel a[href=?]",
                    new_inat_import_path(project_site: site.id))
      assert_select(".panel form[action=?]",
                    refresh_count_project_updates_path(
                      project_id: @project.id
                    ))
    end

    # MO's count and its toggle move down beside Add All, out of the
    # row that used to hold the import button.
    def test_mo_controls_sit_outside_the_panel
      inat_import_site

      get(:index, params: { project_id: @project.id })

      assert_select(".panel #project_updates_count", count: 0)
      assert_select("#project_updates_count")
    end

    def test_a_site_not_importing_offers_no_link
      site = ProjectExternalSite.create!(
        project: @project, external_site: external_sites(:inaturalist)
      )

      get(:index, params: { project_id: @project.id })

      assert_select("a[href=?]",
                    new_inat_import_path(project_site: site.id), count: 0)
    end

    # --- the iNat candidate count (#5729) ----------------------------

    # The count a site admin reads on the External Sites tab, here
    # beside the button a project admin starts the import with. Stored
    # when iNat last answered, so the page asks iNat nothing.
    def test_index_shows_the_inat_candidate_count
      save_target_lookups
      site = inat_import_site(remote_project_id: "303327")
      site.record_candidate_count(238)

      get(:index, params: { project_id: @project.id })

      assert_response(:success)
      assert_select("##{candidates_region} p",
                    text: :project_sites_candidates.t(count: 238).
                          as_displayed)
      # Both sit outside the region the job replaces, so they stay
      # put while the number changes.
      assert_select("form[action=?]",
                    refresh_count_project_updates_path(
                      project_id: @project.id
                    ))
      assert_select("a[href=?]", Inat::ProjectSearch.new(site).url)
      assert_not_requested(:get, inat_api_matcher("observations"))
    end

    # A stored number is only as good as its date, so the page says
    # which, and says so when there is no date yet.
    def test_index_dates_the_count_it_shows
      save_target_lookups
      site = inat_import_site(remote_project_id: "303327")

      get(:index, params: { project_id: @project.id })

      assert_select("##{candidates_region} p",
                    text: :project_sites_count_never_checked.t.as_displayed)

      site.record_candidate_count(238)
      get(:index, params: { project_id: @project.id })

      assert_select(
        "##{candidates_region} p",
        text: :project_sites_count_checked.
              t(time: site.reload.candidate_count_checked_at.web_time).
              as_displayed
      )
    end

    # A search built from targets iNat has not answered for yet would
    # show something narrower than the count means, so the link waits.
    def test_index_links_no_search_until_the_targets_are_looked_up
      inat_import_site

      get(:index, params: { project_id: @project.id })

      assert_response(:success)
      assert_select("#inat_target_lookup_progress")
      assert_select("a[href^=?]", Inat::Constants::SITE, count: 0)
      assert_not_requested(:get, inat_api_matcher("observations"))
    end

    # A project MO may not import for has no count to show, and the
    # page asks iNat nothing.
    def test_index_without_an_inat_import_row_asks_inat_nothing
      get(:index, params: { project_id: @project.id })

      assert_response(:success)
      assert_select("##{candidates_region}", count: 0)
      assert_not_requested(:get, inat_api_matcher("observations"))
    end

    # The button queues the job and answers at once; the job replaces
    # the number on the page when iNat answers.
    def test_refresh_count_queues_the_job
      site = inat_import_site(remote_project_id: "303327")

      assert_enqueued_with(job: InatCandidateCountJob, args: [site]) do
        post(:refresh_count, params: { project_id: @project.id },
                             as: :turbo_stream)
      end

      assert_response(:success)
      assert_flash_success
      assert_select("turbo-stream[action=update][target$=_flash]")
      assert_not_requested(:get, inat_api_matcher("observations"))
    end

    # A count waits on every target having a saved lookup, so the
    # button starts those too: a project admin has no other way to,
    # and without them the count job has nothing to ask iNat for.
    def test_refresh_count_looks_up_the_targets_it_is_waiting_on
      inat_import_site

      assert_enqueued_with(job: InatTargetLookupJob, args: [@project]) do
        post(:refresh_count, params: { project_id: @project.id },
                             as: :turbo_stream)
      end

      assert_flash_success
    end

    def test_refresh_count_with_every_target_looked_up_asks_for_no_lookups
      save_target_lookups
      inat_import_site(remote_project_id: "303327")

      assert_no_enqueued_jobs(only: InatTargetLookupJob) do
        post(:refresh_count, params: { project_id: @project.id },
                             as: :turbo_stream)
      end
    end

    # The lookup job ticks its progress on a separate stream, so the
    # tab listens to both or the progress line sits still until the
    # lookups finish.
    def test_index_listens_for_lookup_progress_and_for_the_count
      inat_import_site

      get(:index, params: { project_id: @project.id })

      [InatTargetLookupJob, InatCandidateCountJob].each do |job|
        assert_select(
          "turbo-cable-stream-source[signed-stream-name=?]",
          Turbo::StreamsChannel.signed_stream_name(job.stream(@project)),
          { count: 1 },
          "#{job} broadcasts to a stream the page does not listen to"
        )
      end
    end

    def test_refresh_count_redirects_without_turbo
      inat_import_site(remote_project_id: "303327")

      post(:refresh_count, params: { project_id: @project.id })

      assert_redirected_to(
        project_updates_path(project_id: @project.id, show_excluded: false)
      )
    end

    # Nothing to count, so nothing to refresh.
    def test_refresh_count_without_an_inat_import_row
      assert_no_enqueued_jobs(only: InatCandidateCountJob) do
        post(:refresh_count, params: { project_id: @project.id },
                             as: :turbo_stream)
      end

      assert_response(:not_found)
    end

    private

    def candidates_region
      Views::Controllers::Projects::Candidates::REGION_ID
    end

    # The count only reads as a count once every target has a saved
    # lookup; without them the region shows lookup progress instead.
    # The search follows the project's constraints always (#5853), so
    # a project with targets needs these.
    def save_target_lookups
      (@project.target_names + @project.target_locations).each do |target|
        InatTargetLookup.record(
          target, 4242, version: Inat::TargetSearch.matching_version(target)
        )
      end
    end

    def inat_import_site(**args)
      ProjectExternalSite.create!(
        project: @project, external_site: external_sites(:inaturalist),
        importing: true, **args
      )
    end

    # A candidate and a copy of it made into one occurrence, so the
    # Updates list shows only the primary.
    def occurrence_of_two_candidates
      primary = @matching_obs
      member = primary.dup
      member.update!(occurrence_id: nil, rss_log_id: nil)
      candidates = @project.new_candidate_observations
      assert_includes(candidates, member, "premise: the copy is a candidate")
      occurrence = Occurrence.create!(user: primary.user,
                                      primary_observation: primary)
      [primary, member].each do |obs|
        obs.update_column(:occurrence_id, occurrence.id)
      end
      [primary, member]
    end

    # Helper to pull observations from the rendered view for assertions.
    def assigns_grid_observations
      # Parse grid box ids from response body.
      response.body.scan(/id="box_(\d+)"/).map do |match|
        Observation.find(match.first.to_i)
      end
    end
  end
end
