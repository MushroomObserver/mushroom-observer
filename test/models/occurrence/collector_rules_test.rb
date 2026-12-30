# frozen_string_literal: true

require("test_helper")

class Occurrence::CollectorRulesTest < UnitTestCase
  def setup
    @slip_obs = observations(:minimal_unknown_obs)
    @copy = observations(:coprinus_comatus_obs)
    [@slip_obs, @copy].each { |obs| obs.update_column(:occurrence_id, nil) }
    @andrew = participants(:karwowski_participant)
    @rolf = participants(:rolf_participant)
  end

  def test_a_login_only_collector_is_dropped
    link(@slip_obs, @andrew, :entered)
    link(@copy, @rolf, :inat_login)
    join

    assert_empty(collected(@copy))
    assert_nil(@copy.reload.collector)
    assert_equal([@andrew], collected(@slip_obs).map(&:participant))
  end

  def test_a_weaker_member_takes_the_winner_keeping_its_source
    link(@slip_obs, @andrew, :entered)
    link(@copy, @rolf, :owner_default)
    join

    assert_equal([[@andrew, "owner_default"]],
                 collected(@copy).map { |l| [l.participant, l.source] })
    assert_equal("Andrew Karwowski", @copy.reload.collector)
  end

  def test_a_change_to_the_winner_reaches_the_weaker_member
    link(@slip_obs, @andrew, :entered)
    link(@copy, @rolf, :inat_field)
    join

    @slip_obs.reload.update!(collector: rolf.login)

    assert_equal([@rolf], collected(@copy).map(&:participant))
  end

  def test_a_tie_is_a_conflict_and_changes_nothing
    link(@slip_obs, @andrew, :entered)
    link(@copy, @rolf, :entered)
    occurrence = join

    assert_equal([@rolf], collected(@copy).map(&:participant))
    assert_equal([@slip_obs, @copy].map(&:id).sort,
                 Occurrence::CollectorRules.new(occurrence).conflicts.
                   map { |member| member.observation.id }.sort)
  end

  def test_agreeing_members_have_no_conflict
    link(@slip_obs, @andrew, :entered)
    link(@copy, @andrew, :inat_field)
    occurrence = join

    assert_empty(Occurrence::CollectorRules.new(occurrence).conflicts)
    assert_equal("inat_field", collected(@copy).sole.source)
  end

  private

  def link(obs, participant, source)
    Observation::ParticipantSync.new(obs).assign!([participant], source:)
  end

  def join
    occurrence = Occurrence.create!(user: rolf, primary_observation: @slip_obs)
    @slip_obs.reload.update!(occurrence:)
    @copy.reload.update!(occurrence:)
    occurrence
  end

  def collected(obs)
    ObservationParticipant.collected.where(observation: obs).order(:id).to_a
  end
end
