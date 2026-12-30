# frozen_string_literal: true

require("test_helper")

module Projects
  class CollectorConflictsControllerTest < FunctionalTestCase
    def setup
      super
      @project = projects(:falmouth_2023_09_project)
      @obs = @project.observations.order(:id).to_a
      @andrew = participants(:karwowski_participant)
      Observation::ParticipantSync.new(@obs[3]).assign!([@andrew])
    end

    def test_show_a_conflict
      occurrence, outsider = build_conflict

      login("dick")
      get(:show, params: { project_id: @project.id })

      panel = "#participant_conflict_#{occurrence.id}"
      assert_select("#{panel} a[href='#{occurrence_path(occurrence.id)}']")
      assert_select("#{panel} input[name='resolve[keep]']" \
                    "[value='#{outsider.id}']")
      people = [@andrew, participants(:rolf_participant)]
      people.reverse! if outsider.id < @obs[3].id
      merge = new_participant_merge_path(participant_id: people.last.id,
                                         into: people.first.id)
      assert_select("#{panel} a[href='#{merge}']")
    end

    def test_show_with_no_conflicts
      login("dick")
      get(:show, params: { project_id: @project.id })

      assert_select("#collector_conflict_none")
    end

    def test_resolve_keeps_one_side
      occurrence, outsider = build_conflict

      login("dick")
      post(:create, params: { project_id: @project.id, n: "0",
                              resolve: { occurrence_id: occurrence.id,
                                         keep: outsider.id } })

      assert_redirected_to(project_collector_conflict_path(
                             project_id: @project.id, n: "0"
                           ))
      assert_equal([participants(:rolf_participant)],
                   @obs[3].reload.participants.to_a)
      assert_empty(Occurrence::CollectorRules.new(occurrence).conflicts)
    end

    def test_resolve_keeps_everyone_named
      occurrence, outsider = build_conflict

      login("dick")
      post(:create, params: { project_id: @project.id,
                              resolve: { occurrence_id: occurrence.id } })

      both = [@andrew, participants(:rolf_participant)].map(&:id).sort
      assert_equal(both, outsider.reload.participants.map(&:id).sort)
      assert_equal(both, @obs[3].reload.participants.map(&:id).sort)
    end

    def test_resolve_without_a_conflict
      login("dick")
      post(:create, params: { project_id: @project.id,
                              resolve: { occurrence_id: 0 } })

      assert_flash_error
      assert_redirected_to(project_collector_conflict_path(
                             project_id: @project.id
                           ))
    end

    private

    # An Occurrence joining one of the Project's Observations to one
    # outside it, each naming a different collector from a typed value.
    def build_conflict
      outsider = observations(:coprinus_comatus_obs)
      outsider.update_column(:occurrence_id, nil)
      Observation::ParticipantSync.new(outsider).
        assign!([participants(:rolf_participant)])
      occurrence = Occurrence.create!(user: rolf, primary_observation: @obs[3])
      [@obs[3], outsider].each { |obs| obs.reload.update!(occurrence:) }
      [occurrence, outsider]
    end
  end
end
