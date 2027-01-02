# frozen_string_literal: true

require("test_helper")

class Participant::SlipHandlesTest < UnitTestCase
  # Answers for the handles a test names; anything else is not on iNat.
  class FakeInat
    def initialize(accounts) = @accounts = accounts
    def find(login) = @accounts.fetch(login, :missing)
  end

  def setup
    super
    @one = observations(:minimal_unknown_obs)
    @two = observations(:detailed_unknown_obs)
    @three = observations(:coprinus_comatus_obs)
  end

  def test_a_confirmed_handle_and_name_make_a_participant
    slip(@one, "Steven Bergey", "inat @mushycarrots 387213088")
    slip(@two, "Steven Bergey", "iNat: @mushycarrots")
    slip(@three, "mushycarrots")
    matcher = matcher("mushycarrots" => bergey)
    result = result_for(matcher, "mushycarrots")

    assert_equal(:create, result.action)
    assert_equal("Steven Bergey", result.name)
    assert_equal(["Steven Bergey", "mushycarrots"], result.spellings)
    assert_equal([@one.id, @two.id, @three.id].sort, result.obs_ids.sort)

    participant = matcher.apply(result)

    assert_equal("mushycarrots", participant.inat_username)
    assert_equal(participant, Participant.matching("mushycarrots"))
    assert_equal("Steven Bergey", @three.reload.collector)
    assert_equal([participant],
                 @three.observation_participants.map(&:participant))
  end

  def test_a_different_name_on_inat_waits_for_review
    slip(@one, "Steven Bergey", "@mushycarrots")
    slip(@two, "Steven Bergey", "@mushycarrots")
    result = result_for(matcher("mushycarrots" =>
                                  { login: "mushycarrots", name: "Jeff" }),
                        "mushycarrots")

    assert_equal(:review, result.action)
    assert_match(/Jeff/, result.note)
    assert_equal([@one.id, @two.id].sort, result.obs_ids.sort)
  end

  def test_a_handle_inat_does_not_know_suggests_a_near_one
    users(:mary).update!(inat_username: "abyssal")
    slip(@one, "Alexander Dowd", "Dowd #F-28 iNat: @nbyssl")
    result = result_for(matcher({}), "nbyssl")

    assert_equal(:review, result.action)
    assert_match(/not on iNat; perhaps abyssal/, result.note)
  end

  # A misread of the User's name is kept as a spelling too.
  def test_a_users_handle_gathers_their_spellings
    slip(@one, "Rolf Singer", "@rolfs_inat")
    slip(@two, "Rolf Singar", "@rolfs_inat")
    users(:rolf).update!(inat_username: "rolfs_inat")
    result = result_for(matcher({}), "rolfs_inat")

    assert_equal(:user, result.action)
    assert_equal(users(:rolf), result.target)
    assert_equal(["Rolf Singer", "Rolf Singar", "rolfs_inat"],
                 result.spellings)
    assert_equal([@one.id, @two.id].sort, result.obs_ids.sort)
  end

  # An account with no name entered is the person when its login is the
  # handle; iNat's name then vouches for the slips.
  def test_a_nameless_account_with_the_handle_as_login
    users(:katrina).update!(name: "")
    login = users(:katrina).login
    slip(@one, "K. Smith", "@#{login}")
    result = result_for(matcher(login => { login:, name: "Katrina Smith" }),
                        login.downcase)

    assert_equal(:user, result.action)
    assert_equal(users(:katrina), result.target)
    assert_includes(result.spellings, "K. Smith")
  end

  def test_slips_naming_different_people_wait_for_review
    slip(@one, "Steven Bergey", "@mushycarrots")
    slip(@two, "Jeff Carrot", "@mushycarrots")
    result = result_for(matcher("mushycarrots" => bergey), "mushycarrots")

    assert_equal(:review, result.action)
    assert_equal("slips disagree on the name", result.note)
  end

  def test_one_slip_and_no_name_on_inat_waits_for_review
    slip(@one, "Terra Wight", "@twight")
    result = result_for(matcher("twight" => { login: "twight", name: "" }),
                        "twight")

    assert_equal(:review, result.action)
  end

  def test_emails_and_the_word_inat_are_not_handles
    slip(@one, "Steven Bergey", "someone@example.org @inat 387213088")
    handles = matcher({}).handles

    assert_not(handles.key?("example"))
    assert_not(handles.key?("inat"))
  end

  private

  def slip(obs, collector, codes = nil)
    obs.update_columns(collector:, collector_user_id: nil,
                       notes: codes ? { Other_Codes: codes } : {})
    ObservationParticipant.where(observation: obs).delete_all
  end

  def matcher(accounts)
    Participant::SlipHandles.new(lookup: FakeInat.new(accounts))
  end

  def result_for(matcher, handle)
    matcher.results.find { |result| result.handle == handle }
  end

  def bergey = { login: "mushycarrots", name: "Steven Bergey" }
end
