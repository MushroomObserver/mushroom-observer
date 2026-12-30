# frozen_string_literal: true

require("test_helper")

module Projects
  class ParticipantsControllerTest < FunctionalTestCase
    def setup
      super
      @project = projects(:falmouth_2023_09_project)
      @obs = @project.observations.order(:id).to_a
      @andrew = participants(:karwowski_participant)
      Observation::ParticipantSync.new(@obs[3]).assign!([@andrew])
      set_collector(@obs[0], "Andy Karwowsky")
      set_collector(@obs[1], "Beth and Andrew Karwowski")
    end

    def test_index_for_admins_only
      login("rolf")
      get(:index, params: { project_id: @project.id })
      assert_redirected_to(project_path(@project.id))

      login("dick")
      get(:index, params: { project_id: @project.id })
      assert_response(:success)
      assert_select("#project_participants a[href='" \
                    "#{participant_path(@andrew.id)}']")
      assert_select("#project_participants a[href='" \
                    "#{observations_path(project: @project.id,
                                         participant: @andrew.id)}']",
                    text: "1")
      assert_select(".participant-suggestion input[name='attach[texts][]']" \
                    "[value='Andy Karwowsky']")
      assert_select("input[name='attach[candidate]'][value='p#{@andrew.id}']")
      assert_select("input[name='attach[name]'][value='Andy Karwowsky']")
      assert_select("button[name='attach[use]']",
                    text: :participant_attach_to.l(name: @andrew.name,
                                                   count: 2))
      assert_select("input[name='distinguish[text]'][value='Andy Karwowsky']")
      assert_select("textarea[name='split_text[names]']",
                    text: "Beth\nAndrew Karwowski")
    end

    def test_index_with_nothing_to_confirm
      set_collector(@obs[0], nil)
      set_collector(@obs[1], nil)
      set_collector(@obs[2], nil)
      login("dick")
      get(:index, params: { project_id: @project.id })

      assert_select("#participant_suggestions_none")
    end

    def test_attach_to_the_suggested_participant
      login("dick")
      post(:attach, params: { project_id: @project.id, attach: {
             texts: ["Andy Karwowsky"], candidate: "p#{@andrew.id}",
             use: "Attach"
           } })

      assert_redirected_to(project_participants_path(project_id: @project.id))
      assert_flash_success
      assert_equal("Andrew Karwowski", @obs[0].reload.collector)
    end

    def test_attach_to_a_new_participant
      login("dick")
      post(:attach, params: { project_id: @project.id, attach: {
             texts: ["Andy Karwowsky"], candidate: "p#{@andrew.id}",
             name: "Andrzej Karwowsky", new: "Create"
           } })

      created = Participant.find_by(name: "Andrzej Karwowsky")
      assert_not_nil(created, "Cannot find the new Participant")
      assert_equal([created], @obs[0].reload.participants.to_a)
    end

    def test_attach_warns_of_kept_spellings
      other = Participant.create!(name: "Someone Else")
      set_collector(@obs[0], "A. Karwowski")
      login("dick")
      post(:attach, params: { project_id: @project.id, attach: {
             texts: ["A. Karwowski"], candidate: "p#{other.id}", use: "x"
           } })

      assert_flash_warning
    end

    def test_attach_needs_texts_and_a_participant
      login("dick")
      post(:attach, params: { project_id: @project.id,
                              attach: { candidate: "p#{@andrew.id}" } })
      assert_flash_error

      post(:attach, params: { project_id: @project.id,
                              attach: { texts: ["Andy Karwowsky"],
                                        candidate: "" } })
      assert_flash_error
      assert_equal("Andy Karwowsky", @obs[0].reload.collector)
    end

    def test_distinguish
      login("dick")
      post(:distinguish, params: { project_id: @project.id, distinguish: {
             text: "Andy Karwowsky", other: "Andrew Karwowski"
           } })

      assert_redirected_to(project_participants_path(project_id: @project.id))
      assert(ParticipantDistinction.pairs_among(
        ["Andy Karwowsky", "Andrew Karwowski"]
      ).any?)
    end

    def test_split
      login("dick")
      post(:split, params: { project_id: @project.id, split_text: {
             text: "Beth and Andrew Karwowski",
             names: "Beth Karwowski\nAndrew Karwowski"
           } })

      assert_redirected_to(project_participants_path(project_id: @project.id))
      assert_equal("Beth Karwowski, Andrew Karwowski",
                   @obs[1].reload.collector)
    end

    def test_split_needs_two_names
      login("dick")
      post(:split, params: { project_id: @project.id, split_text: {
             text: "Beth and Andrew Karwowski", names: "Beth Karwowski"
           } })

      assert_flash_error
      assert_empty(@obs[1].reload.participants)
    end

    def test_index_lists_a_collector_conflict
      occurrence, outsider = build_conflict

      login("dick")
      get(:index, params: { project_id: @project.id })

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

    def test_resolve_keeps_one_side
      occurrence, outsider = build_conflict

      login("dick")
      post(:resolve, params: { project_id: @project.id,
                               resolve: { occurrence_id: occurrence.id,
                                          keep: outsider.id } })

      assert_redirected_to(project_participants_path(project_id: @project.id))
      assert_equal([participants(:rolf_participant)],
                   @obs[3].reload.participants.to_a)
      assert_empty(Occurrence::CollectorRules.new(occurrence).conflicts)
    end

    def test_resolve_keeps_everyone_named
      occurrence, outsider = build_conflict

      login("dick")
      post(:resolve, params: { project_id: @project.id,
                               resolve: { occurrence_id: occurrence.id } })

      both = [@andrew, participants(:rolf_participant)].map(&:id).sort
      assert_equal(both, outsider.reload.participants.map(&:id).sort)
      assert_equal(both, @obs[3].reload.participants.map(&:id).sort)
    end

    def test_resolve_without_a_conflict
      login("dick")
      post(:resolve, params: { project_id: @project.id,
                               resolve: { occurrence_id: 0 } })

      assert_flash_error
      assert_redirected_to(project_participants_path(project_id: @project.id))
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

    def set_collector(obs, text)
      obs.update_columns(collector: text, collector_user_id: nil)
      ObservationParticipant.where(observation: obs).delete_all
    end
  end
end
