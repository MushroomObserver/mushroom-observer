# frozen_string_literal: true

require("test_helper")

class Observation::ParticipantSyncTest < UnitTestCase
  def test_a_new_observation_links_its_owner_as_a_default_collector
    obs = Observation.create!(user: mary, when: Time.zone.today,
                              where: "Somewhere")

    link = collected(obs).sole
    assert_users_equal(mary, link.participant.user)
    assert_equal("owner_default", link.source)
  end

  def test_a_collector_naming_a_user_links_their_participant
    obs = observations(:minimal_unknown_obs)
    obs.update!(collector: rolf.login)

    link = collected(obs).sole
    assert_equal(participants(:rolf_participant), link.participant)
    assert_equal("entered", link.source)
  end

  def test_a_collector_matching_a_spelling_links_that_participant
    obs = observations(:minimal_unknown_obs)
    obs.update!(collector: "A. Karwowski")

    assert_equal([participants(:karwowski_participant)],
                 collected(obs).map(&:participant))
    assert_equal("A. Karwowski", obs.reload.collector,
                 "The text is kept as typed")
  end

  def test_an_unknown_collector_stays_text_without_a_link
    obs = observations(:minimal_unknown_obs)
    obs.update!(collector: "Svetlana McCoy-Rusanova")

    assert_empty(collected(obs))
    assert_equal("Svetlana McCoy-Rusanova", obs.reload.collector)
  end

  def test_changing_the_collector_replaces_the_link
    obs = observations(:minimal_unknown_obs)
    obs.update!(collector: "A. Karwowski")
    obs.update!(collector: rolf.login)

    assert_equal([participants(:rolf_participant)],
                 collected(obs).map(&:participant))
  end

  def test_the_collector_source_is_recorded
    obs = observations(:minimal_unknown_obs)
    obs.collector_source = :inat_login
    obs.update!(collector: "akarwowski")

    assert_equal("inat_login", collected(obs).sole.source)
  end

  def test_unrelated_saves_leave_the_links_alone
    obs = observations(:minimal_unknown_obs)
    obs.update!(collector: "A. Karwowski")
    link = collected(obs).sole
    obs.update!(notes: { Other: "changed" })

    assert_equal([link], collected(obs))
  end

  def test_assigning_one_participant_with_an_account
    obs = observations(:minimal_unknown_obs)
    rolf_p = participants(:rolf_participant)
    Observation::ParticipantSync.new(obs).assign!([rolf_p])

    obs.reload
    assert_users_equal(rolf, obs.collector_user)
    assert_equal(rolf.unique_text_name, obs.collector)
    assert_equal([rolf_p], collected(obs).map(&:participant))
  end

  def test_assigning_joint_collectors_builds_the_text
    obs = observations(:minimal_unknown_obs)
    andrew = participants(:karwowski_participant)
    beth = Participant.create!(name: "Beth Karwowski")
    Observation::ParticipantSync.new(obs).assign!([beth, andrew])

    obs.reload
    assert_equal("Beth Karwowski, Andrew Karwowski", obs.collector)
    assert_nil(obs.collector_user_id)
    assert_equal([andrew, beth].sort_by(&:id),
                 collected(obs).map(&:participant).sort_by(&:id))
  end

  def test_assigning_nobody_clears_the_collector
    obs = observations(:minimal_unknown_obs)
    obs.update!(collector: "A. Karwowski")
    Observation::ParticipantSync.new(obs).assign!([])

    assert_nil(obs.reload.collector)
    assert_empty(collected(obs))
  end

  def test_assigning_a_merged_participant_links_its_survivor
    obs = observations(:minimal_unknown_obs)
    andrew = participants(:karwowski_participant)
    old = participants(:hidden_participant)
    old.update!(merged_into: andrew)
    Observation::ParticipantSync.new(obs).assign!([old])

    assert_equal([andrew], collected(obs).map(&:participant))
  end

  def test_a_chosen_participant_sets_the_collector
    obs = observations(:minimal_unknown_obs)
    andrew = participants(:karwowski_participant)
    obs.update!(collector: "anything typed",
                collector_participant_id: andrew.id)

    assert_equal("Andrew Karwowski", obs.reload.collector)
    assert_equal([andrew], collected(obs).map(&:participant))
  end

  def test_the_form_creates_a_participant_for_a_new_name
    obs = observations(:minimal_unknown_obs)
    obs.form_creates_participants = true
    obs.update!(collector: "Zelda Newcomer")

    created = collected(obs).sole.participant
    assert_equal("Zelda Newcomer", created.name)
    assert_equal(["Zelda Newcomer"], created.spellings.map(&:spelling))
  end

  def test_the_form_leaves_several_people_as_text
    obs = observations(:minimal_unknown_obs)
    obs.form_creates_participants = true
    obs.update!(collector: "Zelda Newcomer and Otto Other")

    assert_empty(collected(obs))
    assert_nil(Participant.find_by(name: "Zelda Newcomer and Otto Other"))
  end

  def test_a_new_name_outside_the_form_stays_text
    obs = observations(:minimal_unknown_obs)
    obs.update!(collector: "Zelda Newcomer")

    assert_empty(collected(obs))
  end

  private

  def collected(obs)
    ObservationParticipant.collected.where(observation: obs).order(:id).to_a
  end
end
