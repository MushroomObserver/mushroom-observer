# frozen_string_literal: true

require("test_helper")

class FieldSlipClaimTest < UnitTestCase
  def setup
    @obs = observations(:detailed_unknown_obs)
  end

  def test_take_claims_a_free_observation
    claim = FieldSlipClaim.take(observation_id: @obs.id, user: dick)

    assert_equal(dick, claim.user)
    assert(claim.live?)
    assert_equal(claim, FieldSlipClaim.holder(@obs.id))
  end

  def test_take_renews_the_holders_claim
    first = FieldSlipClaim.take(observation_id: @obs.id, user: dick)
    first.update_column(:expires_at, 1.minute.from_now)

    renewed = FieldSlipClaim.take(observation_id: @obs.id, user: dick)

    assert(renewed.expires_at > 10.minutes.from_now)
  end

  def test_take_leaves_someone_elses_live_claim_alone
    FieldSlipClaim.take(observation_id: @obs.id, user: dick)

    assert_nil(FieldSlipClaim.take(observation_id: @obs.id, user: rolf))
    assert_equal(dick, FieldSlipClaim.holder(@obs.id).user)
  end

  def test_a_lapsed_claim_counts_as_none
    FieldSlipClaim.take(observation_id: @obs.id, user: dick).
      update_column(:expires_at, 1.minute.ago)

    assert_nil(FieldSlipClaim.holder(@obs.id))
    assert_equal(rolf, FieldSlipClaim.take(observation_id: @obs.id,
                                           user: rolf).user)
  end

  # Two people claiming at once: the second insert loses the race.
  def test_take_returns_nil_when_another_claim_lands_first
    claim = FieldSlipClaim.new(observation_id: @obs.id)
    claim.define_singleton_method(:update!) do |**|
      raise(ActiveRecord::RecordNotUnique)
    end

    FieldSlipClaim.stub(:find_or_initialize_by, claim) do
      assert_nil(FieldSlipClaim.take(observation_id: @obs.id, user: rolf))
    end
  end

  def test_release_lets_go_of_only_the_users_claim
    FieldSlipClaim.take(observation_id: @obs.id, user: dick)

    FieldSlipClaim.release(observation_id: @obs.id, user: rolf)
    assert(FieldSlipClaim.holder(@obs.id))

    FieldSlipClaim.release(observation_id: @obs.id, user: dick)
    assert_nil(FieldSlipClaim.holder(@obs.id))
  end
end
