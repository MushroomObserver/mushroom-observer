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

    # A member nobody has looked at, which is what arriving
    # unattended leaves behind (#5853).
    def unreviewed_member
      @project.add_observation(@matching_obs, unreviewed: true)
      @matching_obs
    end

    # One list, each row carrying the action its state calls for.
    def test_the_page_lists_members_nobody_has_looked_at
      obs = unreviewed_member
      get(:index, params: { project_id: @project.id })

      assert_select("#box_#{obs.id}")
      assert_select("#update_footer_#{obs.id} button",
                    text: :project_updates_reviewed.l)
      assert_select("#update_footer_#{obs.id} button",
                    { text: :add.ti, count: 0 })
    end

    # Marking one reviewed takes its box off the page, the way
    # adding a candidate does.
    def test_marking_one_reviewed_removes_its_box
      obs = unreviewed_member
      post(:review_observation,
           params: { project_id: @project.id, id: obs.id },
           format: :turbo_stream)

      assert_response(:success)
      assert_select("turbo-stream[action='remove']" \
                    "[target='box_#{obs.id}']")
      assert_not(ProjectObservation.find_by(
        project: @project, observation: obs
      ).unreviewed)
    end

    # The queue lists members and candidates alike, so clearing it
    # settles both: candidates join already reviewed.
    def test_marking_all_reviewed_clears_the_queue
      unreviewed_member
      candidate = Observation.create!(
        name: names(:coprinus_comatus), user: users(:rolf),
        location: locations(:burbank), when: Time.zone.now
      )
      assert_includes(Observation.project_new_candidates(@project),
                      candidate)

      post(:review_all, params: { project_id: @project.id })

      assert_flash_success
      assert_empty(Observation.project_review_queue(@project))
      row = ProjectObservation.find_by(project: @project,
                                       observation: candidate)
      assert_not_nil(row, "The candidate should have joined")
      assert_not(row.unreviewed, "What a coordinator settled is reviewed")
    end

    # Add All speaks for what is waiting to join, not for what
    # the project already holds.
    def test_add_all_leaves_members_alone
      obs = unreviewed_member
      post(:add_all, params: { project_id: @project.id })

      assert(ProjectObservation.find_by(
        project: @project, observation: obs
      ).unreviewed, "Adding candidates settles nothing for a member")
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

    # Add All puts the excluded ones back, so the excluded list
    # offers it whether or not anything is waiting to be added.
    def test_add_all_is_offered_on_the_excluded_list
      @project.exclude_observation(@matching_obs)

      get(:index, params: { project_id: @project.id, show_excluded: "1" })

      assert_equal(0, Observation.project_new_candidates(@project).count)
      assert_select("form[action^=?]",
                    add_all_project_updates_path(project_id: @project.id))
    end

    # An empty excluded list has nothing to put back.
    def test_add_all_is_not_offered_on_an_empty_excluded_list
      get(:index, params: { project_id: @project.id, show_excluded: "1" })

      assert_select("form[action^=?]",
                    add_all_project_updates_path(project_id: @project.id),
                    count: 0)
    end

    # --- the iNat candidate count (#5729) ----------------------------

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
      assert_no_flash
      assert_select(
        "turbo-stream[action=update][target=?]",
        Views::Controllers::Projects::Candidates::STATUS_ID
      )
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

      assert_response(:success)
    end

    def test_refresh_count_with_every_target_looked_up_asks_for_no_lookups
      save_target_lookups
      inat_import_site(remote_project_id: "303327")

      assert_no_enqueued_jobs(only: InatTargetLookupJob) do
        post(:refresh_count, params: { project_id: @project.id },
                             as: :turbo_stream)
      end
    end

    def test_refresh_count_redirects_without_turbo
      inat_import_site(remote_project_id: "303327")

      post(:refresh_count, params: { project_id: @project.id })

      assert_flash_success
      assert_redirected_to(
        project_updates_path(project_id: @project.id, show_excluded: false)
      )
    end

    # The External Sites panel offers the count before its form has
    # been saved, so the button starts the row the count is stored on.
    def test_refresh_count_without_an_inat_row_starts_one
      assert_enqueued_jobs(1, only: InatCandidateCountJob) do
        post(:refresh_count, params: { project_id: @project.id },
                             as: :turbo_stream)
      end

      assert_response(:success)
      site = @project.project_external_sites.
             find_by!(external_site: external_sites(:inaturalist))
      assert_nil(site.remote_project_id)
      assert_not(site.importing)
    end

    # No constraints and no iNat project: nothing to count.
    def test_refresh_count_with_nothing_to_search
      project = projects(:rolf_project)
      assert_not(project.constraints?)

      assert_no_enqueued_jobs(only: InatCandidateCountJob) do
        post(:refresh_count, params: { project_id: project.id },
                             as: :turbo_stream)
      end

      assert_response(:not_found)
      assert_empty(project.project_external_sites)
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
