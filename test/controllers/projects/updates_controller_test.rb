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
        use_constraints: true, importing: true
      )

      get(:index, params: { project_id: @project.id })

      assert_select("a[href=?]",
                    new_inat_import_path(project_site: site.id))
    end

    def test_a_site_not_importing_offers_no_link
      site = ProjectExternalSite.create!(
        project: @project, external_site: external_sites(:inaturalist),
        use_constraints: true
      )

      get(:index, params: { project_id: @project.id })

      assert_select("a[href=?]",
                    new_inat_import_path(project_site: site.id), count: 0)
    end

    # --- the iNat candidate count (#5729) ----------------------------

    # The count a site admin reads on the External Sites tab, here
    # beside the button a project admin starts the import with.
    def test_index_shows_the_inat_candidate_count
      site = inat_import_site(remote_project_id: "303327")
      stub_candidate_count(238)

      get(:index, params: { project_id: @project.id })

      assert_response(:success)
      assert_select("##{candidates_region} p",
                    text: :project_sites_candidates.t(count: 238).
                          as_displayed)
      assert_select(
        "##{candidates_region} form[action=?]",
        refresh_count_project_updates_path(project_id: @project.id)
      )
      assert_select("##{candidates_region} a[href=?]",
                    Inat::ProjectSearch.new(site).url)
    end

    # A search built from targets iNat has not answered for yet would
    # show something narrower than the count means, so the link waits.
    def test_index_links_no_search_until_the_targets_are_looked_up
      inat_import_site(use_constraints: true)

      get(:index, params: { project_id: @project.id })

      assert_response(:success)
      assert_select("#inat_target_lookup_progress")
      assert_select("##{candidates_region} a", count: 0)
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

    def test_refresh_count_turbo_stream
      inat_import_site(remote_project_id: "303327")
      stub_candidate_count(12)

      post(:refresh_count, params: { project_id: @project.id },
                           as: :turbo_stream)

      assert_response(:success)
      assert_select("turbo-stream[action='replace'][target=?]",
                    candidates_region)
      assert_flash_success
      assert_requested(:get, inat_api_matcher("observations"))
    end

    def test_refresh_count_redirects_without_turbo
      inat_import_site(remote_project_id: "303327")
      stub_candidate_count(12)

      post(:refresh_count, params: { project_id: @project.id })

      assert_redirected_to(
        project_updates_path(project_id: @project.id, show_excluded: false)
      )
    end

    # Nothing to count, so nothing to refresh.
    def test_refresh_count_without_an_inat_import_row
      post(:refresh_count, params: { project_id: @project.id },
                           as: :turbo_stream)

      assert_response(:not_found)
      assert_not_requested(:get, inat_api_matcher("observations"))
    end

    private

    def candidates_region
      Views::Controllers::Projects::Updates::InatCandidates::REGION_ID
    end

    def inat_import_site(**args)
      ProjectExternalSite.create!(
        project: @project, external_site: external_sites(:inaturalist),
        importing: true, **args
      )
    end

    def stub_candidate_count(total)
      stub_request(:get, inat_api_matcher("observations")).
        to_return(status: 200, body: { total_results: total }.to_json)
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
