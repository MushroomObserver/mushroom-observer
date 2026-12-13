# frozen_string_literal: true

require("test_helper")

# MO's half of adding what matches a project without anyone starting
# it (#5853).
class ProjectAutoAddJobTest < ActiveJob::TestCase
  def setup
    super
    @project = projects(:rare_fungi_project)
  end

  def candidate_ids
    @project.new_candidate_observations.pluck(:id)
  end

  def test_a_project_that_did_not_ask_keeps_its_candidates
    assert_not(@project.add_automatically)
    candidate_ids
    before = @project.observations.count

    ProjectAutoAddJob.perform_now

    assert_equal(before, @project.reload.observations.count)
  end

  # Nobody has looked at what arrives this way, which is what the
  # review queue is for.
  def test_the_candidates_join_unreviewed
    @project.update!(add_automatically: true)
    candidates = candidate_ids
    assert_not_empty(candidates,
                     "Test needs a project fixture with candidates")

    ProjectAutoAddJob.perform_now

    added = ProjectObservation.where(project: @project,
                                     observation_id: candidates)
    assert_equal(candidates.sort, added.pluck(:observation_id).sort)
    assert(added.all?(&:unreviewed),
           "What arrives unattended arrives unreviewed")
  end

  # An Observation a coordinator said does not belong stays out, run
  # after run.
  def test_an_excluded_observation_stays_out
    @project.update!(add_automatically: true)
    excluded = @project.new_candidate_observations.first
    @project.exclude_observation(excluded)

    ProjectAutoAddJob.perform_now

    assert_not(@project.reload.observations.include?(excluded))
  end

  # A second run has nothing left to add.
  def test_a_second_run_adds_nothing
    @project.update!(add_automatically: true)
    ProjectAutoAddJob.perform_now
    count = @project.reload.observations.count

    ProjectAutoAddJob.perform_now

    assert_equal(count, @project.reload.observations.count)
  end
end
