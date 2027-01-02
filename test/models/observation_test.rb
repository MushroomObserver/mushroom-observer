# frozen_string_literal: true

require("test_helper")
# test Observation model
class ObservationTest < UnitTestCase
  include ActiveJob::TestHelper

  def create_new_objects
    @cc_obs = Observation.new
    @cc_obs.user = mary
    @cc_obs.when = Time.zone.now
    @cc_obs.where = "Glendale, California"
    @cc_obs.notes = "New"
    @cc_obs.name = names(:fungi)

    @cc_nam = Naming.new
    @cc_nam.user = mary
    @cc_nam.name = names(:fungi)
    @cc_nam.observation = @cc_obs
  end

  ##############################################################################

  # Add an observation to the database
  def test_show_url_uses_permanent_obs_form
    obs = observations(:minimal_unknown_obs)

    assert_equal("#{MO.http_domain}/obs/#{obs.id}", obs.show_url,
                 "Observation URLs that leave the site must use the " \
                 "/obs/ form, the only one open to logged-out visitors")
  end

  def test_create
    create_new_objects
    assert_kind_of(Observation, observations(:minimal_unknown_obs))
    assert_kind_of(Observation, @cc_obs)
    assert_kind_of(Naming, namings(:minimal_unknown_naming))
    assert_kind_of(Naming, @cc_nam)
    assert_save(@cc_obs)
    assert_save(@cc_nam)
  end

  def test_update
    create_new_objects
    assert_save(@cc_nam)
    assert_equal(names(:fungi), @cc_nam.name)
    @cc_nam.name = names(:coprinus_comatus)
    assert_save(@cc_nam)
    @cc_nam.reload
    assert_equal(names(:coprinus_comatus).search_name, @cc_nam.text_name)
  end

  # Test setting a name using a string
  def test_validate
    create_new_objects
    @cc_obs.user = nil
    @cc_obs.when = nil   # no longer an error, defaults to today
    @cc_obs.where = nil  # no longer an error, defaults to Location.unknown
    assert_not(@cc_obs.save)
    assert_equal(1, @cc_obs.errors.count)
    assert_equal(:validate_observation_user_missing.t,
                 @cc_obs.errors[:user].first)
  end

  def test_destroy
    create_new_objects
    assert_save(@cc_obs)
    assert_save(@cc_nam)
    @cc_obs.destroy
    assert_raise(ActiveRecord::RecordNotFound) { Observation.find(@cc_obs.id) }
    assert_raise(ActiveRecord::RecordNotFound) { Naming.find(@cc_nam.id) }
  end

  def test_remove_image_twice
    img1 = images(:commercial_inquiry_image)
    img2 = images(:disconnected_coprinus_comatus_image)
    img3 = images(:connected_coprinus_comatus_image)
    obs = observations(:minimal_unknown_obs)
    obs.images = [img1, img2, img3]
    obs.thumb_image = img1

    obs.remove_image(img1)
    remaining = [img2, img3].min_by(&:id)
    assert_equal(remaining, obs.thumb_image)

    obs.remove_image(remaining)
    last = ([img2, img3] - [remaining]).first
    assert_equal(last, obs.thumb_image)
  end

  # #5314 follow-up: an observation should not be saved with images
  # and a null thumbnail (which renders as a blank index box). The
  # before_save self-heals when the images are loaded.
  def test_ensure_thumb_image_present_on_save
    img1 = images(:commercial_inquiry_image)
    img2 = images(:disconnected_coprinus_comatus_image)
    obs = observations(:minimal_unknown_obs)
    obs.images = [img1, img2]
    obs.thumb_image_id = nil

    obs.save!

    assert_equal([img1, img2].min_by(&:id).id, obs.reload.thumb_image_id,
                 "Saving with images but no thumb should set the oldest " \
                 "image as the thumbnail")
  end

  # A chosen thumbnail is left alone.
  def test_ensure_thumb_image_present_keeps_existing_thumb
    img1 = images(:commercial_inquiry_image)
    img2 = images(:disconnected_coprinus_comatus_image)
    obs = observations(:minimal_unknown_obs)
    obs.images = [img1, img2]
    obs.thumb_image = img2

    obs.save!

    assert_equal(img2.id, obs.reload.thumb_image_id)
  end

  # An imageless observation saves with a nil thumbnail, untouched.
  def test_ensure_thumb_image_present_no_op_without_images
    obs = observations(:minimal_unknown_obs)
    obs.images = []
    obs.thumb_image_id = nil

    obs.save!

    assert_nil(obs.reload.thumb_image_id)
  end

  # #5317: an imageless observation in an occurrence takes a sibling's
  # image as its thumbnail, so it is not blank in the index.
  def test_ensure_thumb_image_present_uses_occurrence_sibling
    sibling = observations(:coprinus_comatus_obs)
    assert(sibling.images.any?, "fixture sibling should have images")
    imageless = observations(:minimal_unknown_obs)
    imageless.images = []
    imageless.update_columns(thumb_image_id: nil)
    occ = Occurrence.create!(user: sibling.user, primary_observation: sibling)
    sibling.update!(occurrence: occ)
    imageless.update!(occurrence: occ)

    imageless.thumb_image_id = nil
    imageless.save!

    assert_equal(sibling.images.min_by(&:id).id,
                 imageless.reload.thumb_image_id,
                 "An imageless occurrence member should adopt a sibling's " \
                 "oldest image as its thumbnail")
  end

  # ------------------------------------------
  #  Test owner id, favorites, NamingConsensus
  # ------------------------------------------

  def obs_consensus(fixture_name)
    Observation::NamingConsensus.new(observations(fixture_name))
  end

  # Only use this for one-off's. Re-use the consensus in a repeated test
  def change_vote(obs, naming, vote, user)
    consensus = ::Observation::NamingConsensus.new(obs)
    consensus.change_vote(naming, vote, user)
  end

  def test_change_vote_requires_a_user
    obs = observations(:coprinus_comatus_obs)
    naming = obs.namings.first
    consensus = ::Observation::NamingConsensus.new(obs)

    error = assert_raises(ArgumentError) do
      consensus.change_vote(naming, Vote.next_best_vote)
    end
    assert_includes(error.message, "change_vote needs a user")
  end

  # Test Observer's Prefered ID
  def test_observer_preferred_id
    # obs = observations(:owner_only_favorite_ne_consensus)
    consensus = obs_consensus(:owner_only_favorite_ne_consensus)
    assert_equal(names(:tremella_mesenterica), consensus.owner_preference)

    consensus = obs_consensus(:owner_only_favorite_eq_consensus)
    assert_equal(names(:boletus_edulis), consensus.owner_preference)

    # previously untested bug: this obs does not have a naming.
    obs = observations(:owner_only_favorite_eq_fungi)
    # fix: give it a "fungi" naming from another fixture.
    nam = namings(:detailed_unknown_naming)
    nam.update(observation_id: obs.id)
    consensus = Observation::NamingConsensus.new(obs.reload)
    assert_equal(names(:fungi), consensus.owner_preference)

    # obs Site ID is Fungi, but owner did not propose a Name
    consensus = obs_consensus(:minimal_unknown_obs)
    assert_not(consensus.owner_preference)

    consensus = obs_consensus(:owner_multiple_favorites)
    assert_not(consensus.owner_preference)

    consensus = obs_consensus(:owner_uncertain_favorite)
    assert_not(consensus.owner_preference)
  end

  # Pins the model-layer flow that drives the title's
  # "Observer Preference" line (`OwnerNamingLine.visible_for?` →
  # `NamingConsensus#owner_preference`): when the owner proposes
  # a NEW naming and casts a higher vote on it than on their
  # previous favorite, `owner_preference` should reflect the
  # new naming's name on the very next call. (UI-side: the
  # title isn't currently re-rendered after a vote
  # turbo_stream, so the visible title stays stale until a full
  # page reload — that's pre-existing behavior, not changed by
  # the obs-title Phlex refactor.)
  def test_owner_preference_updates_when_higher_vote_on_new_naming
    obs = observations(:owner_only_favorite_ne_consensus)
    consensus = ::Observation::NamingConsensus.new(obs)
    assert_equal(names(:tremella_mesenterica), consensus.owner_preference)

    # Drop the existing favorite to a lower-than-max vote so the
    # new naming can outrank it without exceeding `Vote.maximum_vote`.
    owner = obs.user
    old_favorite = namings(:tremella_mesenterica_naming)
    consensus.change_vote(old_favorite, Vote.next_best_vote, owner)
    new_naming = ::Naming.create!(observation: obs, name: names(:fungi),
                                  user: owner)
    consensus.change_vote(new_naming, Vote.maximum_vote, owner)

    refreshed = ::Observation::NamingConsensus.new(obs.reload)
    assert_equal(names(:fungi), refreshed.owner_preference,
                 "owner_preference should track the highest-voted " \
                 "owner naming, not preserve the first favorite")
  end

  def test_change_vote_weakened_favorite
    vote = votes(:owner_only_favorite_ne_consensus)
    change_vote(vote.observation, vote.naming, Vote.min_pos_vote, vote.user)
    vote.reload

    assert_equal(true, vote.favorite,
                 "Weakened favorite should remain favorite")
  end

  # Prove that when user's favorite vote is deleted,
  # user's 2nd positive vote becomes user's favorite
  def test_change_vote_2nd_positive_choice_becomes_favorite
    naming_top = namings(:unequal_positive_namings_top_naming)
    obs = naming_top.observation
    user = naming_top.user
    old_2nd_choice = votes(:unequal_positive_namings_obs_2nd_vote)

    change_vote(obs, naming_top, Vote.delete_vote, user)
    old_2nd_choice.reload

    assert_equal(true, old_2nd_choice.favorite)
  end

  def test_clean_votes_destroys_other_users_votes_when_name_changes
    # `NamingConsensus#clean_votes` is called by NamingsController#update
    # when a user renames a naming — votes by anyone else become stale
    # (they voted on a different identification) so we destroy them,
    # but preserve the editor's own vote.
    obs = observations(:coprinus_comatus_obs)
    naming = namings(:coprinus_comatus_naming)
    consensus = Observation::NamingConsensus.new(obs)
    user_ids = naming.votes.map(&:user_id)
    assert_includes(user_ids, rolf.id, "fixture: rolf voted")
    assert_includes(user_ids, mary.id, "fixture: mary voted")

    consensus.clean_votes(naming, names(:agaricus_campestris), rolf)

    remaining = naming.votes.reload.map(&:user_id)
    assert_includes(remaining, rolf.id, "editor's vote preserved")
    assert_not_includes(remaining, mary.id, "other user's vote destroyed")
  end

  def test_clean_votes_noop_when_name_unchanged
    # No-op early return when the new name matches the current one.
    obs = observations(:coprinus_comatus_obs)
    naming = namings(:coprinus_comatus_naming)
    consensus = Observation::NamingConsensus.new(obs)
    before = naming.votes.count

    consensus.clean_votes(naming, naming.name, rolf)

    assert_equal(before, naming.votes.reload.count,
                 "no votes destroyed when name didn't change")
  end

  # Prove that when all an Observation's Namings are deprecated,
  # calc_consensus returns the synonym of the consensus with the highest vote.
  def test_calc_consensus_all_namings_deprecated
    obs = observations(:all_namings_deprecated_obs)
    winning_naming = namings(:all_namings_deprecated_winning_naming)
    consensus = Observation::NamingConsensus.new(obs)
    assert_equal(winning_naming, consensus.consensus_naming)
  end

  # --------------------------------------

  def test_herbarium_records
    assert_not(observations(:strobilurus_diminutivus_obs).specimen)
    assert_empty(observations(:strobilurus_diminutivus_obs).herbarium_records)
    assert(observations(:detailed_unknown_obs).specimen)
    assert_not(observations(:detailed_unknown_obs).herbarium_records.empty?)
  end

  def test_minimal_map_observation
    obs = observations(:minimal_unknown_obs)
    atts = obs.attributes.symbolize_keys.slice(:id, :lat, :lng, :location_id)
    min_map = Mappable::MinimalObservation.new(atts)
    assert_objs_equal(locations(:burbank), min_map.location)
    assert_equal(locations(:burbank).id, min_map.location_id)

    # try passing the instance
    atts = atts.except(:location_id).merge(location: obs.location)
    min_map = Mappable::MinimalObservation.new(atts)
    assert_objs_equal(locations(:burbank), min_map.location)
    assert_equal(locations(:burbank).id, min_map.location_id)

    assert(min_map.observation?)
    assert_not(min_map.location?)
    assert_not(min_map.lat_lng_dubious?)

    min_map.location = locations(:albion)
    assert_objs_equal(locations(:albion), min_map.location)
    assert_equal(locations(:albion).id, min_map.location_id)

    min_map.location = nil
    assert_nil(min_map.location)
    assert_nil(min_map.location_id)
  end

  # Prove that unique_format_name returns blank string on error
  def test_unique_format_name_rescue
    obs = Observation.first
    obs.name.display_name = nil # mess up display_name to cause error
    assert_equal("", obs.unique_format_name)
  end

  # --------------------------------------
  #  Test email notification heuristics.
  # --------------------------------------
  def test_email_notification_1
    NameTracker.all.map(&:destroy)

    obs = observations(:coprinus_comatus_obs)

    # Make sure Rolf has requested emails.
    rolf.email_comments_owner = true
    rolf.email_comments_response = true
    rolf.email_observations_naming = true
    rolf.email_observations_consensus = true
    assert_save(rolf)

    # Make sure observation name starts as Coprinus comatus.
    assert_equal(names(:coprinus_comatus), obs.name)

    # Observation owner is not notified if comment added by themselves.
    # (Rolf owns coprinus_comatus_obs, one naming, two votes, conf. around 1.5.)
    # (But Mary will get a comment-response email because she has a naming.)
    # CommentAdd now uses deliver_later.
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      Comment.create(
        summary: "This is Rolf...",
        target: obs,
        current_user: rolf
      )
    end

    # Observation owner is not notified if naming added by themselves.
    # NameProposal now uses deliver_later.
    new_naming = Naming.create(
      observation: obs,
      name: names(:agaricus_campestris),
      vote_cache: 0,
      user: rolf
    )
    assert_equal(names(:coprinus_comatus), obs.reload.name)

    # Observation owner is not notified if consensus changed by themselves.
    # ConsensusChange now uses deliver_later.
    change_vote(obs, new_naming, 3, rolf)
    assert_equal(names(:agaricus_campestris), obs.reload.name)

    # Make Rolf opt out of all emails.
    rolf.email_comments_owner = false
    rolf.email_comments_response = false
    rolf.email_observations_naming = false
    rolf.email_observations_consensus = false
    assert_save(rolf)

    # Rolf should not be notified of anything here, either...
    # But Mary still will get something for having the naming.
    # CommentAdd now uses deliver_later.
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      Comment.create(
        summary: "This is Dick...",
        target: obs.reload,
        current_user: dick
      )
    end

    # NameProposal now uses deliver_later.
    # But Rolf opted out, so no email is sent.
    new_naming = Naming.create(
      observation: obs,
      name: names(:peltigera),
      vote_cache: 0,
      user: dick
    )
    assert_equal(names(:agaricus_campestris), obs.reload.name)

    # Make sure this changes consensus...
    dick.contribution = 2_000_000_000
    assert_save(dick)

    # ConsensusChange now uses deliver_later.
    # But Rolf opted out, so no email is sent.
    change_vote(obs, new_naming, 3, dick)
    assert_equal(names(:peltigera), obs.reload.name)
  end

  def test_email_notification_2
    NameTracker.all.map(&:destroy)

    obs = observations(:coprinus_comatus_obs)

    # Make sure Rolf has requested no emails (will turn on one at a time to be
    # sure the right pref affects the right notification).
    rolf.email_comments_owner = false
    rolf.email_comments_response = false
    rolf.email_observations_naming = false
    rolf.email_observations_consensus = false
    assert_save(rolf)

    # Observation owner is notified if comment added by someone else.
    # CommentAdd now uses deliver_later.
    # (Rolf owns observations(:coprinus_comatus_obs),
    # one naming, two votes, conf. around 1.5.)
    rolf.email_comments_owner = true
    assert_save(rolf)
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      Comment.create(
        summary: "This is Mary...",
        target: obs,
        current_user: mary
      )
    end

    # Observation owner is notified if naming added by someone else.
    # NameProposal now uses deliver_later.
    rolf.email_comments_owner = false
    rolf.email_observations_naming = true
    assert_save(rolf)
    new_naming = nil
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      new_naming = Naming.create(
        observation: obs.reload,
        name: names(:conocybe_filaris),
        vote_cache: 0,
        user: mary
      )
    end

    # Observation owner is notified if consensus changed by someone else.
    # ConsensusChange now uses deliver_later.
    rolf.email_observations_naming = false
    rolf.email_observations_consensus = true
    assert_save(rolf)

    # Gang up on Rolf
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      change_vote(obs, new_naming, 3, dick)
      change_vote(obs, new_naming, 3, katrina)
      change_vote(obs, namings(:coprinus_comatus_naming), -3, katrina)
    end

    # Make sure Mary gets notified if Rolf responds to her comment.
    # CommentAdd now uses deliver_later.
    mary.email_comments_response = true
    assert_save(mary)
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      Comment.create(
        summary: "This is Rolf...",
        target: observations(:coprinus_comatus_obs),
        current_user: rolf
      )
    end
  end

  def test_email_notification_3
    NameTracker.all.map(&:destroy)

    obs = observations(:coprinus_comatus_obs)

    # Make sure Rolf has requested emails.
    rolf.email_comments_owner = true
    rolf.email_comments_response = true
    rolf.email_observations_naming = true
    rolf.email_observations_consensus = true
    assert_save(rolf)

    # Make sure Dick has requested no emails.
    dick.email_comments_owner = false
    dick.email_comments_response = false
    dick.email_observations_naming = false
    dick.email_observations_consensus = false
    assert_save(dick)

    # Make Rolf ignore his own observation (will override prefs).
    Interest.create(
      target: obs,
      user: rolf,
      state: false
    )

    # But make Dick watch it (will override prefs).
    Interest.create(
      target: observations(:coprinus_comatus_obs),
      user: dick,
      state: true
    )

    # Watcher is notified if comment added.
    # CommentAdd now uses deliver_later.
    # (Rolf owns observations(:coprinus_comatus_obs),
    # one naming, two votes, conf. around 1.5.)
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      Comment.create(
        summary: "This is Mary...",
        target: observations(:coprinus_comatus_obs),
        current_user: mary
      )
    end

    # Watcher is notified if naming added.
    # NameProposal now uses deliver_later.
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      Naming.create(
        observation: observations(:coprinus_comatus_obs),
        name: names(:conocybe_filaris),
        vote_cache: 0,
        user: mary
      )
    end

    # Watcher is notified if consensus changed.
    # ConsensusChange now uses deliver_later.
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      change_vote(obs, namings(:coprinus_comatus_other_naming), 3, rolf)
    end
    assert_equal(3,
                 votes(:coprinus_comatus_other_naming_rolf_vote).reload.value)
    assert_save(votes(:coprinus_comatus_other_naming_rolf_vote))

    # Now have Rolf make a bunch of changes...

    # Watcher is also notified of changes in the observation.
    # ObservationChange now uses deliver_later, so we test enqueued emails.
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      obs.notes = "I have new information on this observation."
      obs.save
    end

    # Make sure subsequent changes also enqueue emails.
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      obs.where = "Somewhere else"
      obs.save
    end

    # Same deal with adding and removing images.
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      obs.add_image(images(:disconnected_coprinus_comatus_image))
    end
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      obs.remove_image(images(:disconnected_coprinus_comatus_image))
    end
  end

  def test_email_notification_4
    NameTracker.all.map(&:destroy)

    obs = observations(:coprinus_comatus_obs)
    marys_interest = Interest.create(
      target: observations(:coprinus_comatus_obs),
      user: mary,
      state: false
    )
    dicks_interest = Interest.create(
      target: observations(:coprinus_comatus_obs),
      user: dick,
      state: false
    )
    katrinas_interest = Interest.create(
      target: observations(:coprinus_comatus_obs),
      user: katrina,
      state: false
    )

    # Make change to observation.
    # ObservationChange now uses deliver_later.
    marys_interest.state = true
    assert_save(marys_interest)

    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      observations(:coprinus_comatus_obs).
        notes = "I have new information on this observation."
      observations(:coprinus_comatus_obs).save
    end

    # Add image to observation.
    marys_interest.state = false
    assert_save(marys_interest)
    dicks_interest.state = true
    assert_save(dicks_interest)
    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      obs.reload.add_image(images(:disconnected_coprinus_comatus_image))
    end

    # Destroy observation.
    dicks_interest.state = false
    assert_save(dicks_interest)
    katrinas_interest.state = true
    assert_save(katrinas_interest)

    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      obs.reload.destroy
    end
  end

  def test_email_notification_is_collection_location_change
    NameTracker.all.map(&:destroy)

    obs = observations(:coprinus_comatus_obs)
    Interest.create(target: obs, user: mary, state: true)

    assert_enqueued_with(job: ActionMailer::MailDeliveryJob) do
      obs.update(is_collection_location: !obs.is_collection_location)
    end
  end

  def test_vote_favorite
    @fungi = names(:fungi)
    @name1 = names(:agaricus_campestris)
    @name2 = names(:coprinus_comatus)
    @name3 = names(:conocybe_filaris)

    obs = Observation.create!(
      when: Time.zone.today,
      where: "anywhere",
      name_id: @fungi.id,
      needs_naming: true,
      user: rolf
    )

    namg1 = Naming.create!(
      observation_id: obs.id,
      name_id: @name1.id,
      user: rolf
    )

    namg2 = Naming.create!(
      observation_id: obs.id,
      name_id: @name2.id,
      user: mary
    )

    namg3 = Naming.create!(
      observation_id: obs.id,
      name_id: @name3.id,
      user: dick
    )

    namings = [namg1, namg2, namg3]

    # Okay, nothing has votes yet.
    obs.reload
    consensus = Observation::NamingConsensus.new(obs)
    assert_equal(@fungi, obs.name)
    assert_nil(consensus.consensus_naming)
    assert_not(consensus.owner_voted?(namg1))
    assert_not(consensus.user_voted?(namg1, rolf))
    assert_not(consensus.user_voted?(namg1, mary))
    assert_not(consensus.user_voted?(namg1, dick))
    assert_nil(consensus.users_vote(namg1, obs.user))
    assert_nil(consensus.users_vote(namg1, rolf))
    assert_nil(consensus.users_vote(namg1, mary))
    assert_nil(consensus.users_vote(namg1, dick))
    assert_not(consensus.users_favorite?(namg1, rolf))
    assert_not(consensus.users_favorite?(namg1, mary))
    assert_not(consensus.users_favorite?(namg1, dick))

    # They're all the same, none with votes yet, so first apparently wins.
    consensus.calc_consensus
    obs.reload
    assert_names_equal(@name1, obs.name)
    assert_equal(namg1, consensus.consensus_naming)
    # None of the crew has reviewed the obs.
    rov = ObservationView.find_by(observation_id: obs.id, user_id: rolf.id)
    mov = ObservationView.find_by(observation_id: obs.id, user_id: mary.id)
    dov = ObservationView.find_by(observation_id: obs.id, user_id: mary.id)
    assert_nil(rov)
    assert_nil(mov)
    assert_nil(dov)

    # Play with Rolf's vote for his naming (first naming).
    consensus.change_vote(namg1, 2, rolf)
    namg1.reload
    obs.reload
    assert(consensus.owner_voted?(namg1))
    assert(consensus.user_voted?(namg1, rolf))

    assert(vote = consensus.users_vote(namg1, obs.user))
    assert_equal(vote, consensus.users_vote(namg1, rolf))
    assert(consensus.owners_favorite?(namg1))
    assert(consensus.users_favorite?(namg1, rolf))
    assert_names_equal(@name1, obs.name)
    assert_equal(namg1, consensus.consensus_naming)
    # Check that the obs no longer `needs_naming`
    assert_equal(false, obs.needs_naming)

    consensus.change_vote(namg1, 0.01, rolf)
    namg1.reload
    obs.reload
    assert(consensus.owners_favorite?(namg1))
    assert_names_equal(@name1, obs.name)
    assert_equal(namg1, consensus.consensus_naming)

    consensus.change_vote(namg1, -0.01, rolf)
    namg1.reload
    obs.reload
    assert_not(consensus.owners_favorite?(namg1))
    assert_not(consensus.users_favorite?(namg1, rolf))
    assert_names_equal(@name1, obs.name)
    assert_equal(namg1, consensus.consensus_naming)
    # Check that the obs again `needs_naming`
    assert_equal(true, obs.needs_naming)

    # Play with Rolf's vote for other namings.
    # Make votes namg1: -0.01, namg2: 1, namg3: 0
    consensus.change_vote(namg2, 1, rolf)
    namings.each(&:reload)
    namg2.reload
    obs.reload
    assert_not(consensus.owners_favorite?(namg1))
    assert(consensus.owners_favorite?(namg2))
    assert_not(consensus.owners_favorite?(namg3))
    assert_names_equal(@name2, obs.name)
    assert_equal(namg2, consensus.consensus_naming)
    # Check that the obs again does not `needs_naming`
    assert_equal(false, obs.needs_naming)

    # Make votes namg1: -0.01, namg2: 1, namg3: 2
    consensus.change_vote(namg3, 2, rolf)
    namings.each(&:reload)
    obs.reload
    assert_not(consensus.owners_favorite?(namg1))
    assert_not(consensus.owners_favorite?(namg2))
    assert(consensus.owners_favorite?(namg3))
    assert_names_equal(@name3, obs.name)
    assert_equal(namg3, consensus.consensus_naming)

    # Make votes namg1: 3, namg2: 1, namg3: 2
    consensus.change_vote(namg1, 3, rolf)
    namings.each(&:reload)
    obs.reload
    assert(consensus.owners_favorite?(namg1))
    assert_not(consensus.owners_favorite?(namg2))
    assert_not(consensus.owners_favorite?(namg3))
    assert_names_equal(@name1, obs.name)
    assert_equal(namg1, consensus.consensus_naming)

    # Make votes namg1: 1, namg2: 1, namg3: 2
    consensus.change_vote(namg1, 1, rolf)
    namings.each(&:reload)
    obs.reload
    assert_not(consensus.owners_favorite?(namg1))
    assert_not(consensus.owners_favorite?(namg2))
    assert(consensus.owners_favorite?(namg3))
    assert_names_equal(@name3, obs.name)
    assert_equal(namg3, consensus.consensus_naming)

    # Play with Mary's vote. Make votes:
    # namg1 Agaricus campestris L.: rolf=1.0, mary=1.0
    # namg2 Coprinus comatus (O.F. Müll.) Pers.: rolf=1.0, mary=2.0(*)
    # namg3 Conocybe filaris: rolf=2.0(*), mary=-1.0
    consensus.change_vote(namg1, 1, mary)
    consensus.change_vote(namg2, 2, mary)
    consensus.change_vote(namg3, -1, mary)
    namings.each(&:reload)
    obs.reload
    assert_not(consensus.users_favorite?(namg1, mary))
    assert(consensus.users_favorite?(namg2, mary))
    assert_not(consensus.users_favorite?(namg3, mary))
    assert_names_equal(@name2, obs.name)
    assert_equal(namg2, consensus.consensus_naming)

    # namg1 Agaricus campestris L.: rolf=1.0, mary=1.0(*)
    # namg2 Coprinus comatus (O.F. Müll.) Pers.: rolf=1.0, mary=0.01
    # namg3 Conocybe filaris: rolf=2.0(*), mary=-1.0
    consensus.change_vote(namg2, 0.01, mary)
    namings.each(&:reload)
    obs.reload
    assert(consensus.users_favorite?(namg1, mary))
    assert_not(consensus.users_favorite?(namg2, mary))
    assert_not(consensus.users_favorite?(namg3, mary))
    assert_names_equal(@name1, obs.name)
    assert_equal(namg1, consensus.consensus_naming)

    consensus.change_vote(namg1, -0.01, mary)
    namings.each(&:reload)
    obs.reload
    assert_not(consensus.users_favorite?(namg1, mary))
    assert(consensus.users_favorite?(namg2, mary))
    assert_not(consensus.users_favorite?(namg3, mary))
    assert_not(consensus.users_favorite?(namg1, rolf))
    assert_not(consensus.users_favorite?(namg2, rolf))
    assert(consensus.users_favorite?(namg3, rolf))
    assert_not(consensus.users_favorite?(namg1, dick))
    assert_not(consensus.users_favorite?(namg2, dick))
    assert_not(consensus.users_favorite?(namg3, dick))
    assert_names_equal(@name3, obs.name)
    assert_equal(namg3, consensus.consensus_naming)

    # Check that the obs no longer `needs_naming`
    assert_equal(false, obs.needs_naming)

    # Check that this whole thing marked the obs as reviewed in the ov table
    # for both Rolf and Mary
    rov = ObservationView.find_by(observation_id: obs.id, user_id: rolf.id)
    mov = ObservationView.find_by(observation_id: obs.id, user_id: mary.id)
    assert_equal(true, rov.reviewed)
    assert_equal(true, mov.reviewed)
  end

  # -------------------------------------------------------
  #  Test consensus boost for sub-max votes (Issue #3815)
  # -------------------------------------------------------

  # Test that a "Promising" vote boosts consensus when it's
  # the user's highest vote (no "I'd Call It That" elsewhere).
  def test_consensus_boost_promising_increases_consensus
    obs = Observation.create!(
      when: Time.zone.today, where: "anywhere",
      name_id: names(:fungi).id, needs_naming: true, user: rolf
    )
    namg = Naming.create!(
      observation_id: obs.id, name_id: names(:agaricus_campestris).id,
      user: rolf
    )
    consensus = Observation::NamingConsensus.new(obs)

    # Rolf votes "I'd Call It That" (3.0)
    consensus.change_vote(namg, 3, rolf)
    obs.reload
    namg.reload
    cache_with_one_vote = namg.vote_cache

    # Mary votes "Promising" (2.0) - should boost, not penalize
    consensus.change_vote(namg, 2, mary)
    obs.reload
    namg.reload
    cache_with_boost = namg.vote_cache

    assert(cache_with_boost > cache_with_one_vote,
           "Promising vote should increase consensus, not " \
           "decrease it. Before: #{cache_with_one_vote}, " \
           "After: #{cache_with_boost}")
  end

  # Test that boost does NOT apply when user has a higher vote
  # on another naming (regular algorithm should penalize).
  def test_consensus_no_boost_when_higher_vote_elsewhere
    obs = Observation.create!(
      when: Time.zone.today, where: "anywhere",
      name_id: names(:fungi).id, needs_naming: true, user: rolf
    )
    name1 = names(:agaricus_campestris)
    name2 = names(:coprinus_comatus)
    namg1 = Naming.create!(
      observation_id: obs.id, name_id: name1.id, user: rolf
    )
    namg2 = Naming.create!(
      observation_id: obs.id, name_id: name2.id, user: rolf
    )
    consensus = Observation::NamingConsensus.new(obs)

    # Rolf votes "I'd Call It That" on namg1
    consensus.change_vote(namg1, 3, rolf)
    obs.reload
    namg1.reload
    cache_before = namg1.vote_cache

    # Mary votes "I'd Call It That" on namg2, then
    # "Promising" on namg1. Since her max is 3.0,
    # her "Promising" on namg1 should use regular algorithm.
    consensus.change_vote(namg2, 3, mary)
    consensus.change_vote(namg1, 2, mary)
    obs.reload
    namg1.reload
    cache_after = namg1.vote_cache

    assert(cache_after < cache_before,
           "Promising vote should penalize when user has " \
           "'I'd Call It That' elsewhere. Before: " \
           "#{cache_before}, After: #{cache_after}")
  end

  # Test that "Could Be" also boosts when it's the user's max.
  def test_consensus_boost_could_be
    obs = Observation.create!(
      when: Time.zone.today, where: "anywhere",
      name_id: names(:fungi).id, needs_naming: true, user: rolf
    )
    namg = Naming.create!(
      observation_id: obs.id, name_id: names(:agaricus_campestris).id,
      user: rolf
    )
    consensus = Observation::NamingConsensus.new(obs)

    # Rolf votes "I'd Call It That"
    consensus.change_vote(namg, 3, rolf)
    obs.reload
    namg.reload
    cache_before = namg.vote_cache

    # Mary votes "Could Be" (1.0) as her only vote
    consensus.change_vote(namg, 1, mary)
    obs.reload
    namg.reload

    assert(namg.vote_cache > cache_before,
           "Could Be vote should increase consensus when " \
           "it's user's max. Before: #{cache_before}, " \
           "After: #{namg.vote_cache}")
  end

  # Test that when user's max is "Promising" and they also
  # vote "Could Be" on another name, only "Promising" gets
  # the boost - "Could Be" uses regular algorithm.
  def test_consensus_boost_only_applies_to_max_vote
    obs = Observation.create!(
      when: Time.zone.today, where: "anywhere",
      name_id: names(:fungi).id, needs_naming: true, user: rolf
    )
    name1 = names(:agaricus_campestris)
    name2 = names(:coprinus_comatus)
    namg1 = Naming.create!(
      observation_id: obs.id, name_id: name1.id, user: rolf
    )
    namg2 = Naming.create!(
      observation_id: obs.id, name_id: name2.id, user: rolf
    )
    consensus = Observation::NamingConsensus.new(obs)

    # Rolf votes "I'd Call It That" on both
    consensus.change_vote(namg1, 3, rolf)
    consensus.change_vote(namg2, 3, rolf)
    obs.reload
    namg2.reload
    cache_namg2_before = namg2.vote_cache

    # Mary votes "Promising" on namg1 (boosted), and
    # "Could Be" on namg2 (regular - not her max).
    consensus.change_vote(namg1, 2, mary)
    consensus.change_vote(namg2, 1, mary)
    obs.reload
    namg2.reload

    # namg2 should be penalized because Mary's max vote
    # is "Promising" (on namg1), and her "Could Be" on
    # namg2 is not her max.
    assert(namg2.vote_cache < cache_namg2_before,
           "Could Be should penalize when user's max is " \
           "Promising elsewhere. Before: " \
           "#{cache_namg2_before}, After: #{namg2.vote_cache}")
  end

  # Test that a single "Promising" vote with no higher vote
  # on the naming uses the regular algorithm (no boost).
  def test_consensus_no_boost_without_higher_vote_on_naming
    obs = Observation.create!(
      when: Time.zone.today, where: "anywhere",
      name_id: names(:fungi).id, needs_naming: true, user: mary
    )
    namg = Naming.create!(
      observation_id: obs.id,
      name_id: names(:agaricus_campestris).id, user: mary
    )
    consensus = Observation::NamingConsensus.new(obs)

    # Mary votes "Promising" (2.0) - only vote on this naming.
    # Without a higher vote on the naming, regular algorithm
    # applies. vote_cache = 2.0*w/(w+1) which is always < 2.0.
    consensus.change_vote(namg, 2, mary)
    obs.reload
    namg.reload

    assert(namg.vote_cache.positive?,
           "Single Promising vote should produce positive cache")
    assert(namg.vote_cache < 2.0,
           "Single Promising vote should stay below 2.0 " \
           "(regular algorithm). Got: #{namg.vote_cache}")
  end

  # Test that negative-only voters use regular algorithm.
  def test_consensus_no_boost_for_negative_only_voter
    obs = Observation.create!(
      when: Time.zone.today, where: "anywhere",
      name_id: names(:fungi).id, needs_naming: true, user: rolf
    )
    namg = Naming.create!(
      observation_id: obs.id, name_id: names(:agaricus_campestris).id,
      user: rolf
    )
    consensus = Observation::NamingConsensus.new(obs)

    # Rolf votes "I'd Call It That"
    consensus.change_vote(namg, 3, rolf)
    obs.reload
    namg.reload
    cache_before = namg.vote_cache

    # Mary votes "Doubtful" (-1.0) - negative vote, no boost
    consensus.change_vote(namg, -1, mary)
    obs.reload
    namg.reload

    assert(namg.vote_cache < cache_before,
           "Negative vote should always decrease consensus")
  end

  def test_refresh_needs_naming_column
    Observation.update_all(needs_naming: 0)
    Observation.refresh_needs_naming_column
    assert_equal(true, observations(:minimal_unknown_obs).needs_naming)
    assert_equal(true, observations(:detailed_unknown_obs).needs_naming)
    assert_equal(false, observations(:coprinus_comatus_obs).needs_naming)
    assert_equal(true, observations(:agaricus_campestris_obs).needs_naming)
  end

  def test_project_ownership
    # NOT owned by Bolete project, but owned by Mary
    obs = observations(:minimal_unknown_obs)
    assert_false(obs.can_edit?(rolf))
    assert_true(obs.can_edit?(mary))
    assert_false(obs.can_edit?(dick))

    # IS owned by Bolete project, AND owned by Mary
    # (Dick is member of Bolete project)
    obs = observations(:detailed_unknown_obs)
    assert_false(obs.can_edit?(rolf))
    assert_true(obs.can_edit?(mary))
    assert_true(obs.can_edit?(dick))
  end

  def test_open_membership_project_ownership
    # Part of Burbank project, but owned by Roy
    obs = observations(:owner_accepts_general_questions)
    assert_false(obs.can_edit?(rolf))
    assert_true(obs.can_edit?(roy)) # Owner & project admin
    assert_false(obs.can_edit?(katrina)) # Project member
  end

  def test_imageless
    # has image
    assert_true(observations(:coprinus_comatus_obs).has_backup_data?)

    # has species_list
    assert_true(observations(:minimal_unknown_obs).has_backup_data?)

    # has specimen
    assert_true(observations(:amateur_obs).has_backup_data?)

    # not enough notes
    assert_false(observations(:agaricus_campestrus_obs).has_backup_data?)
  end

  def test_dump_votes
    obs = observations(:coprinus_comatus_obs)
    # Add a Naming with no votes to completely test dump_votes.
    no_votes_naming = Naming.new(
      observation_id: obs.id,
      name_id: names(:fungi).id,
      user_id: rolf.id
    )
    no_votes_naming.save!
    votes = "#{obs.namings.first.id} Agaricus campestris L.: " \
              "mary=3.0(*), rolf=-3.0\n" \
            "#{obs.namings.second.id} Coprinus comatus (O.F. Müll.) Pers.: " \
              "mary=1.0(*), rolf=2.0(*)\n" \
            "#{no_votes_naming.id} Fungi: no votes"

    assert_equal(votes, obs.dump_votes)
  end

  # --------------------------------------------------
  #  Notes: Test methods related to serialized notes
  # --------------------------------------------------

  def test_notes_export_format
    assert_equal(
      "",
      observations(:minimal_unknown_obs).notes_export_formatted
    )

    assert_equal(
      "Found in a strange place... & with śtrangè characters™",
      observations(:detailed_unknown_obs).notes_export_formatted
    )
    assert_equal(
      "substrate: soil",
      observations(:substrate_notes_obs).notes_export_formatted
    )
    assert_equal(
      "substrate: soil\nOther: slimy",
      observations(:substrate_and_other_notes_obs).notes_export_formatted
    )
  end

  def test_notes_show_format
    assert_equal(
      "", observations(:minimal_unknown_obs).notes_show_formatted
    )
    assert_equal(
      "Found in a strange place... & with śtrangè characters™",
      observations(:detailed_unknown_obs).notes_show_formatted
    )
    assert_equal(
      "+substrate+: soil",
      observations(:substrate_notes_obs).notes_show_formatted
    )
    assert_equal(
      "+substrate+: soil\n+Other+: slimy",
      observations(:substrate_and_other_notes_obs).notes_show_formatted
    )
  end

  # `extra:` headings (the field-slip headings on the observation form)
  # land after the template, before "Other", and never duplicate a
  # heading an earlier part already claims. See #4932.
  def test_form_notes_parts_with_extra_headings
    user = users(:rolf)
    obs = observations(:minimal_unknown_obs)
    extra = FieldSlip::NOTE_HEADINGS.map(&:to_s)

    user.update!(notes_template: "")
    assert_equal(["Odor/Taste", "Trees/Shrubs", "Substrate", "Habit", "Other"],
                 obs.form_notes_parts(user, extra: extra),
                 "Other must appear once, last")

    user.update!(notes_template: "Cap, Substrate")
    assert_equal(["Cap", "Substrate", "Odor/Taste", "Trees/Shrubs",
                  "Habit", "Other"],
                 obs.form_notes_parts(user, extra: extra),
                 "a templated heading keeps its own position")
  end

  # Heading comparison ignores case, so a differently-cased template
  # heading still claims the field-slip one rather than doubling it.
  def test_form_notes_parts_extra_dedup_ignores_case
    user = users(:rolf)
    obs = observations(:minimal_unknown_obs)
    user.update!(notes_template: "substrate, odor/taste")

    parts = obs.form_notes_parts(user,
                                 extra: FieldSlip::NOTE_HEADINGS.map(&:to_s))

    assert_equal(["substrate", "odor/taste", "Trees/Shrubs", "Habit", "Other"],
                 parts)
  end

  # Prove that notes parts for Views are assembled in this order
  #   - notes_template parts, in order listed in notes_template
  #   - orphaned parts, in order that they appear in Observation
  #   - Other
  def test_form_notes_parts
    # no template and no notes
    obs   = observations(:minimal_unknown_obs)
    parts = ["Other"]
    assert_equal(parts, obs.form_notes_parts(obs.user))

    # no template and Other notes
    obs   = observations(:detailed_unknown_obs)
    parts = ["Other"]
    assert_equal(parts, obs.form_notes_parts(obs.user))

    # no template and orphaned notes
    obs   = observations(:substrate_notes_obs)
    parts = %w[substrate Other]
    assert_equal(parts, obs.form_notes_parts(obs.user))

    # no template, and orphaned notes and Other notes
    obs   = observations(:substrate_and_other_notes_obs)
    parts = %w[substrate Other]
    assert_equal(parts, obs.form_notes_parts(obs.user))

    # template and no notes
    obs   = observations(:templater_noteless_obs)
    parts = ["Cap", "Nearby trees", "odor", "Other"]
    assert_equal(parts, obs.form_notes_parts(obs.user))

    # template and other notes
    obs   = observations(:templater_other_notes_obs)
    parts = ["Cap", "Nearby trees", "odor", "Other"]
    assert_equal(parts, obs.form_notes_parts(obs.user))

    # template and orphaned notes
    obs   = observations(:templater_orphaned_notes_obs)
    parts = ["Cap", "Nearby trees", "odor", "orphaned caption", "Other"]
    assert_equal(parts, obs.form_notes_parts(obs.user))

    # template and notes for a template part
    obs   = observations(:template_only_obs)
    parts = ["Cap", "Nearby trees", "odor", "Other"]
    assert_equal(parts, obs.form_notes_parts(obs.user))

    # template and notes for a template part and Other notes
    obs   = observations(:template_and_other_notes_obs)
    parts = ["Cap", "Nearby trees", "odor", "Other"]
    assert_equal(parts, obs.form_notes_parts(obs.user))

    # template and notes for a template part and orphaned part
    obs   = observations(:template_and_orphaned_notes_obs)
    parts = ["Cap", "Nearby trees", "odor", "orphaned caption", "Other"]
    assert_equal(parts, obs.form_notes_parts(obs.user))

    # template and notes for a template part, orphaned part, Other,
    # with order scrambled in the Observation
    obs   = observations(:template_and_orphaned_notes_scrambled_obs)
    parts = ["Cap", "Nearby trees", "odor", "orphaned caption 1",
             "orphaned caption 2", "Other"]
    assert_equal(parts, obs.form_notes_parts(obs.user))
  end

  # Prove that part value is returned for the given key,
  # including any required normalization of the key
  def test_notes_parts_values
    obs = observations(:template_and_orphaned_notes_scrambled_obs)
    assert_equal("red", obs.notes_part_value("Cap"))
    assert_equal("pine", obs.notes_part_value("Nearby trees"))
  end

  # A template heading that differs from the stored key only in case
  # owns that key (notes_orphaned_parts dedups case-insensitively), so
  # it must render the stored value rather than blank.
  def test_notes_part_value_matches_stored_key_case_insensitively
    user = users(:rolf)
    user.update!(notes_template: "odor/taste")
    obs = observations(:minimal_unknown_obs)
    obs.update!(notes: { "Odor/Taste": "farinaceous" })

    assert_equal(["odor/taste", "Other"], obs.form_notes_parts(user),
                 "template heading should own the stored key, not duplicate it")
    assert_equal("farinaceous", obs.notes_part_value("odor/taste"))
  end

  # nil notes were seen in the wild
  def test_notes_nil
    obs = Observation.create!(name_id: names(:fungi).id, when_str: "2020-07-05",
                              notes: nil, user: mary)

    assert_nothing_raised do
      obs.notes[:Collector]
    rescue StandardError => e
      flunk(
        "It shouldn't throw \"#{e.message}\" when reading part of a nil Note"
      )
    end
  end

  # empty string notes were seen in the wild
  def test_notes_empty_string
    obs = Observation.create!(name_id: names(:fungi).id,
                              when_str: "2020-07-05", notes: "",
                              user: mary)
    assert_nothing_raised do
      obs.notes[:Collector]
    rescue StandardError => e
      flunk(
        "It shouldn't throw \"#{e.message}\" when reading part of " \
        "a Note that's an empty string"
      )
    end
  end

  def test_make_sure_no_observations_are_misspelled
    good = names(:peltigera)
    bad  = names(:petigera)
    misspelled_obs = Observation.where(name: good)
    misspelled_obs.each do |obs|
      obs.update_columns(name_id: bad.id)
      assert_operator(obs.updated_at, :<, 1.minute.ago)
    end
    Observation.make_sure_no_observations_are_misspelled
    misspelled_obs.each do |obs|
      assert_names_equal(good, obs.reload.name)
      assert_operator(obs.updated_at, :<, 1.minute.ago)
    end
  end

  def test_gps_hidden
    obs = observations(:unknown_with_lat_lng)
    assert_in_delta(34.1622, obs.lat)
    assert_in_delta(-118.3521, obs.lng)
    assert_in_delta(34.1622, obs.public_lat)
    assert_in_delta(-118.3521, obs.public_lng)

    obs.update_attribute(:gps_hidden, true)
    assert_nil(obs.public_lat)
    assert_nil(obs.public_lng)
    obs.current_user = obs.user
    assert_in_delta(34.1622, obs.public_lat)
    assert_in_delta(-118.3521, obs.public_lng)
  end

  def test_check_requirements_no_user
    fungi = names(:fungi)
    exception = assert_raise(ActiveRecord::RecordInvalid) do
      Observation.create!(name_id: fungi.id)
    end
    assert_match(:validate_observation_user_missing.t, exception.message)
  end

  def test_check_requirements_future_date
    fungi = names(:fungi)
    exception = assert_raise(ActiveRecord::RecordInvalid) do
      Observation.create!(name_id: fungi.id, when: Time.zone.today + 2.days,
                          user: mary)
    end
    assert_match(:validate_future_time.t, exception.message)
  end

  def test_check_requirements_future_time
    fungi = names(:fungi)
    exception = assert_raise(ActiveRecord::RecordInvalid) do
      # Note that 'when' gets automagically converted to Date
      Observation.create!(name_id: fungi.id, when: 2.days.from_now,
                          user: mary)
    end
    assert_match(:validate_future_time.t, exception.message)
  end

  def test_check_requirements_invalid_year
    fungi = names(:fungi)
    exception = assert_raise(ActiveRecord::RecordInvalid) do
      Observation.create!(name_id: fungi.id, when: Date.new(1499, 1, 1),
                          user: mary)
    end
    assert_match(:validate_invalid_year.t, exception.message)
  end

  def test_check_requirements_where_too_long
    fungi = names(:fungi)
    exception = assert_raise(ActiveRecord::RecordInvalid) do
      Observation.create!(name_id: fungi.id, where: "X" * 1025,
                          user: mary)
    end
    assert_match(:validate_observation_where_too_long.t, exception.message)
  end

  def test_check_requirements_where_no_latitude
    fungi = names(:fungi)
    exception = assert_raise(ActiveRecord::RecordInvalid) do
      Observation.create!(name_id: fungi.id, lng: 90.0, user: mary)
    end
    assert_match(:runtime_lat_long_error.t, exception.message)
  end

  def test_check_requirements_where_no_longitude
    fungi = names(:fungi)
    exception = assert_raise(ActiveRecord::RecordInvalid) do
      Observation.create!(name_id: fungi.id, lat: 90.0, user: mary)
    end
    assert_match(:runtime_lat_long_error.t, exception.message)
  end

  def test_check_requirements_where_bad_altitude
    fungi = names(:fungi)
    # Currently all strings are parsable as altitude
    assert_nothing_raised do
      Observation.create!(name_id: fungi.id, alt: "This should be bad",
                          user: mary)
    end
  end

  def test_check_requirements_with_valid_when_str
    fungi = names(:fungi)
    assert_nothing_raised do
      Observation.create!(name_id: fungi.id, when_str: "2020-07-05",
                          user: mary)
    end
  end

  def test_check_requirements_with_invalid_when_str_date
    fungi = names(:fungi)
    exception = assert_raise(ActiveRecord::RecordInvalid) do
      Observation.create!(name_id: fungi.id, when_str: "0000-00-00",
                          user: mary)
    end
    assert_match(:runtime_date_invalid.t, exception.message)
  end

  def test_check_requirements_with_invalid_when_str
    fungi = names(:fungi)
    exception = assert_raise(ActiveRecord::RecordInvalid) do
      Observation.create!(name_id: fungi.id, when_str: "This is not a date",
                          user: mary)
    end
    assert_match(:runtime_date_should_be_yyyymmdd.t, exception.message)
  end

  def test_update_view_stats
    obs = observations(:minimal_unknown_obs)
    assert_nil(obs.last_view)
    assert_equal(0, obs.num_views)
    assert_nil(obs.old_last_view)
    assert_equal(0, obs.old_num_views)
    assert_nil(obs.last_viewed_by(dick))
    assert_nil(obs.old_last_viewed_by(dick))

    obs.update_view_stats(dick)
    assert_operator(obs.last_view, :>=, 2.seconds.ago)
    assert_equal(1, obs.num_views)
    assert_nil(obs.old_last_view)
    assert_equal(0, obs.old_num_views)
    assert_operator(obs.last_viewed_by(dick), :>=, 2.seconds.ago)
    assert_nil(obs.old_last_viewed_by(dick))

    time = 1.day.ago
    obs.update!(last_view: time)
    obs.observation_views.where(user: dick).first.update!(last_view: time)
    # Make sure this is a totally fresh instance.
    obs = Observation.find(obs.id)

    obs.update_view_stats(dick)
    assert_operator(obs.last_view, :>=, 2.seconds.ago)
    assert_equal(2, obs.num_views)
    assert_operator(obs.old_last_view, :>=, time - 2.seconds)
    assert_operator(obs.old_last_view, :<=, time + 2.seconds)
    assert_equal(1, obs.old_num_views)
    assert_operator(obs.last_viewed_by(dick), :>=, 2.seconds.ago)
    assert_operator(obs.old_last_viewed_by(dick), :>=, time - 2.seconds)
    assert_operator(obs.old_last_viewed_by(dick), :<=, time + 2.seconds)
  end

  def test_destroy_orphans_log
    obs = observations(:detailed_unknown_obs)
    log = obs.rss_log
    assert_not_nil(log)
    obs.destroy!
    assert_nil(log.reload.target_id)
  end

  # ----------------------------------------------------------
  #  Scopes: Tests of scopes not completely covered elsewhere
  # ----------------------------------------------------------

  def long_ago
    (Time.zone.today - 400.years).strftime("%Y-%m-%d")
  end

  def a_century_from_now
    (Time.zone.today + 100.years).strftime("%Y-%m,-%d")
  end

  def two_centuries_from_now
    (Time.zone.today + 200.years).strftime("%Y-%m-%d")
  end

  def test_scope_found_on
    obs = observations(:minimal_unknown_obs)
    assert_includes(Observation.found_on(obs.when.to_s), obs)
    assert_empty(Observation.found_on(two_centuries_from_now))
  end

  def test_scope_found_after
    assert_equal(Observation.count,
                 Observation.found_after(long_ago).count)
    assert_empty(Observation.found_after(two_centuries_from_now))
  end

  def test_scope_found_before
    assert_equal(Observation.count,
                 Observation.found_before(two_centuries_from_now).count)
    assert_empty(Observation.found_before(long_ago))
  end

  def test_scope_found_between
    assert_equal(
      Observation.count,
      Observation.found_between(long_ago, two_centuries_from_now).count
    )
    assert_empty(
      Observation.found_between(two_centuries_from_now, long_ago)
    )
  end

  def test_scope_with_vote_by_user
    obs_with_vote_by_rolf = Observation.with_vote_by_user(rolf)
    assert_includes(obs_with_vote_by_rolf,
                    observations(:coprinus_comatus_obs))
    assert_includes(Observation.with_vote_by_user(users(:mary)),
                    observations(:coprinus_comatus_obs))
    assert_not_includes(obs_with_vote_by_rolf,
                        observations(:peltigera_obs))
  end

  def test_scope_without_vote_by_user
    obs = Observation.without_vote_by_user(rolf)
    assert_not_includes(obs, observations(:coprinus_comatus_obs))
    assert_includes(obs, observations(:peltigera_obs))
  end

  # There are no observation views in the fixtures
  def test_scope_reviewed_by_user
    ObservationView.create({ observation_id: observations(:fungi_obs).id,
                             user_id: rolf.id,
                             reviewed: true })
    assert_includes(Observation.reviewed_by_user(rolf),
                    observations(:fungi_obs))
    assert_not_includes(Observation.reviewed_by_user(rolf),
                        observations(:peltigera_obs))
  end

  def test_scope_needs_naming_generally
    assert_includes(Observation.needs_naming_generally,
                    observations(:fungi_obs))
    assert_not_includes(Observation.needs_naming_generally,
                        observations(:peltigera_obs))
  end

  def test_scope_needs_naming
    assert_includes(
      Observation.needs_naming(rolf),
      observations(:fungi_obs)
    )
    assert_not_includes(
      Observation.needs_naming(rolf),
      observations(:peltigera_obs)
    )
  end

  # Regression test for NOT IN NULL bug
  # When observation_views contains a NULL observation_id, the NOT IN clause
  # in not_reviewed_by_user returns no results due to NULL semantics
  def test_scope_not_reviewed_by_user_with_null_observation_id
    # Create a NULL observation_id record in observation_views for rolf
    # This simulates data corruption or a bug that allowed NULL to be inserted
    ObservationView.create!(
      observation_id: nil,
      user_id: rolf.id,
      reviewed: true,
      last_view: Time.zone.now
    )

    # fungi_obs needs naming and rolf hasn't reviewed it
    # This should still be included even with the NULL record
    result = Observation.needs_naming(rolf)
    assert_includes(
      result,
      observations(:fungi_obs),
      "needs_naming scope should return observations even when " \
      "observation_views contains NULL observation_id for the user"
    )
  end

  def test_scope_names
    assert_includes(Observation.names(lookup: names(:peltigera).id),
                    observations(:peltigera_obs))
    assert_not_includes(Observation.names(lookup: names(:fungi)),
                        observations(:peltigera_obs))
  end

  # `this_name` backs Tab::Name::ObsLink::ThisName and the observations
  # index's `name` subaction -- a bare `names(lookup:)` preset, no
  # synonym/subtaxa expansion.
  def test_scope_this_name
    assert_includes(Observation.this_name(names(:peltigera).id),
                    observations(:peltigera_obs))
    assert_not_includes(Observation.this_name(names(:fungi).id),
                        observations(:peltigera_obs))
  end

  def test_scope_clade
    assert_includes(Observation.clade("Agaricales"),
                    observations(:coprinus_comatus_obs))
    assert_not_includes(Observation.clade("Agaricales"),
                        observations(:peltigera_obs))
    # test the scope can handle a genus
    assert_includes(Observation.clade("Tremella"),
                    observations(:owner_only_favorite_ne_consensus))
    assert_includes(Observation.clade("Tremella"),
                    observations(:sortable_obs_users_first_obs))
    assert_includes(Observation.clade("Tremella"),
                    observations(:sortable_obs_users_second_obs))
    assert_not_includes(Observation.clade("Tremella"),
                        observations(:chlorophyllum_rachodes_obs))
    # test the scope can handle a name instance
    assert_includes(Observation.clade(names(:coprinus)),
                    observations(:coprinus_comatus_obs))
  end

  def test_scope_identify_filter
    clade_result = Observation.identify_filter(type: "clade",
                                               term: "Agaricales")
    assert_includes(clade_result, observations(:coprinus_comatus_obs))
    assert_equal(Observation.clade("Agaricales").to_a, clade_result.to_a)

    region_result = Observation.identify_filter(type: "region",
                                                term: "South America")
    assert_equal(Observation.region("South America").to_a,
                 region_result.to_a)

    assert_empty(Observation.identify_filter(type: "bogus", term: "x"))
  end

  def test_scope_by_users
    assert_includes(Observation.by_users(users(:mary)),
                    observations(:minimal_unknown_obs))
    assert_not_includes(Observation.by_users(users(:mary)),
                        observations(:coprinus_comatus_obs))
    assert_empty(Observation.by_users(users(:zero_user)))
  end

  def test_scope_of_name_of_look_alikes
    # Prove that Observations of look-alikes of <Name> include
    # Observations of other Names proposed for Observations of <Name>
    # NOTE: `exclude_consensus` is (currently) asymmetric / noncommunative.
    # I.e., Observations of look-alikes of <Name> does NOT necessarily include
    # Observations of other Names suggested for Observations of <Name>

    # Ensure fixtures aren't broken before testing Observations of look-alikes
    tremella_obs = observations(:owner_only_favorite_ne_consensus)
    t_mesenterica_obs = observations(:sortable_obs_users_second_obs)
    assert_equal(names(:tremella), tremella_obs.name,
                 "Test needs different fixture")
    assert_equal(names(:tremella_mesenterica), t_mesenterica_obs.name,
                 "Test needs different fixture")
    # T. mesenterica was proposed for an Observation of Tremella
    assert_equal(namings(:tremella_mesenterica_naming).observation,
                 tremella_obs,
                 "Test needs different fixture")
    assert_includes(
      Observation.names(lookup: names(:tremella_mesenterica),
                        exclude_consensus: true),
      tremella_obs,
      "Observations of look-alikes of <Name> should include " \
      "Observations of other Names for which <Name> was proposed"
    )
  end

  def test_scope_has_location
    loc = Observation.where(location_id: locations(:nybg_location)).first
    no_loc = Observation.where(location_id: nil).first
    assert_includes(
      Observation.has_location, loc,
      "Observations has_location should include obs at defined location."
    )
    assert_not_includes(
      Observation.has_location, no_loc,
      "Observations has_location should not include obs with no location."
    )
    assert_includes(
      Observation.has_location(false), no_loc,
      "Observations has_location(false) should include obs with no location."
    )
    assert_not_includes(
      Observation.has_location(false), loc,
      "Observations has_location(false) should not include obs with location."
    )
  end

  def test_scope_inat_import
    import = inat_imports(:rolf_inat_import)
    obs = Observation.first
    obs.update!(inat_import: import)

    result = Observation.inat_import(import)
    assert_includes(result, obs)
    assert_not_includes(result, Observation.where.not(id: obs.id).first)
  end

  def test_scope_has_geolocation
    geoloc = Observation.where.not(lat: nil).first
    no_geoloc = Observation.where(lat: nil).first
    assert_includes(
      Observation.has_geolocation, geoloc,
      "Observations has_geolocation should include obs with latitude."
    )
    assert_not_includes(
      Observation.has_geolocation, no_geoloc,
      "Observations has_geolocation should not include obs with no latitude."
    )
    assert_includes(
      Observation.has_geolocation(false), no_geoloc,
      "Observations has_geolocation(false) should include obs with no latitude."
    )
    assert_not_includes(
      Observation.has_geolocation(false), geoloc,
      "Observations has_geolocation(false) shouldn't include obs with latitude."
    )
  end

  def test_scope_location_undefined
    results = Observation.location_undefined
    top_undefined = "Briceland, California, USA"
    # results.count gives counts of each result
    assert_equal(top_undefined, results.first.where)
    assert_equal(
      results.count.first[1],
      Observation.where(where: top_undefined).has_location(false).count
    )
  end

  def nybg
    @nybg ||= locations(:nybg_location)
  end

  def nybg_box
    @nybg_box ||= nybg.bounding_box
  end

  def cal
    @cal ||= locations(:california)
  end

  def cal_box
    @cal_box ||= cal.bounding_box
  end

  def wrangel
    @wrangel ||= locations(:east_lt_west_location)
  end

  # { north: 71.588, south: 70.759, west: 178.648, east: -177.433 }
  def wrangel_box
    @wrangel_box ||= wrangel.bounding_box
  end

  def ecuador_box
    @ecuador_box ||=
      { north: 1.49397, south: -5.06906, east: -75.1904, west: -92.6038 }
  end

  def tiny_box
    e = MO.box_epsilon
    @tiny_box ||= { north: e, south: e, east: e, west: 0 }
  end

  def missing_west_box
    @missing_west_box ||= { north: cal.north, south: cal.south, east: cal.east }
  end

  def outta_bounds_box
    @outta_bounds_box ||=
      { north: 91, south: cal.south, east: cal.east, west: cal.west }
  end

  def north_souther_than_south_box
    @north_souther_than_south_box ||= cal_box.merge(north: cal.south - 10)
  end

  def test_scope_in_box
    obss_in_cal_box = Observation.in_box(**cal_box)
    obss_in_nybg_box = Observation.in_box(**nybg_box)
    quito_obs =
      Observation.create!(
        user: rolf,
        lat: -0.1865944,
        lng: -78.4305382,
        where: "Quito, Ecuador"
      )
    obss_in_ecuador_box = Observation.in_box(**ecuador_box)

    wrangel_obs =
      Observation.create!(
        user: rolf,
        lat: (wrangel.north + wrangel.south) / 2,
        lng: (wrangel.east + wrangel.west) / 2 + wrangel.west,
        where: "Wrangel Island, Russia"
      )
    # lat: 34.1622 lng: -118.3521
    unknown_lat_lng_obs = observations(:unknown_with_lat_lng)
    minimal_unknown_obs = observations(:minimal_unknown_obs)
    obss_in_wrangel_box = Observation.in_box(**wrangel_box)

    # Tests are comparing IDs so the results are legible in the event of failure
    # boxes not straddling 180 deg
    assert_includes(obss_in_cal_box.map(&:id), unknown_lat_lng_obs.id)
    assert_includes(obss_in_ecuador_box.map(&:id), quito_obs.id)
    assert_not_includes(obss_in_nybg_box.map(&:id), unknown_lat_lng_obs.id)
    assert_not_includes(obss_in_cal_box.map(&:id), minimal_unknown_obs.id,
                        "Observation without lat/lon should not be in box")

    # box straddling 180 deg
    assert_includes(obss_in_wrangel_box.map(&:id), wrangel_obs.id)
    assert_not_includes(obss_in_wrangel_box.map(&:id), unknown_lat_lng_obs.id)

    assert_empty(Observation.where(lat: 0.001), "Test needs different fixture")
    assert_empty(
      Observation.in_box(**tiny_box),
      "Observation.in_box should be empty if " \
      "there are no Observations in the box"
    )

    # invalid arguments
    assert_empty(
      Observation.in_box(**missing_west_box),
      "`Observation.in_box` should be empty if an argument is missing"
    )
    assert_empty(
      Observation.in_box(**outta_bounds_box),
      "`Observation.in_box` should be empty if an argument is out of bounds"
    )
    assert_empty(
      Observation.in_box(**north_souther_than_south_box),
      "`Observation.in_box` should be empty if N < S"
    )
  end

  # `gps_hidden` obs keep their private GPS out of the GPS-match path
  # but remain reachable via their labeled location center. See
  # Observation::Scopes#gps_in_box / #cached_location_center_in_box
  # (#4159).
  def test_scope_in_box_excludes_gps_hidden_from_gps_path
    burbank = locations(:burbank)
    lat = burbank.center_lat
    lng = burbank.center_lng
    obs_hidden = Observation.create!(
      user: rolf, when: Time.zone.now,
      location: burbank, lat: lat, lng: lng, gps_hidden: true
    )
    obs_hidden.update_columns(
      location_lat: burbank.center_lat,
      location_lng: burbank.center_lng
    )
    assert_not(obs_hidden.gps_dubious,
               "Burbank GPS inside Burbank bbox shouldn't be dubious")

    # gps_in_box directly: hidden obs must be excluded despite having
    # lat/lng inside the search box (leak prevention).
    assert_not_includes(
      Observation.gps_in_box(Mappable::Box.new(**cal_box)).map(&:id),
      obs_hidden.id,
      "gps_hidden obs must not match gps_in_box via its private GPS"
    )

    # End-to-end in_box still finds it — the location center falls in
    # the cal bbox, so the location-center fallback catches it.
    assert_includes(
      Observation.in_box(**cal_box).map(&:id), obs_hidden.id,
      "gps_hidden obs whose location center is in the box should " \
      "still be returned by in_box via the location-center path"
    )
  end

  # `gps_dubious` obs (GPS >50 km from label bbox) don't match the
  # GPS path but do match via their labeled location center (#4159).
  def test_scope_in_box_excludes_gps_dubious_from_gps_path
    nybg = locations(:nybg_location)
    burbank = locations(:burbank)
    # Label = NYBG, GPS = Burbank — they're ~4000 km apart, so
    # before_save sets gps_dubious = true.
    obs_dubious = Observation.create!(
      user: rolf, when: Time.zone.now,
      location: nybg, lat: burbank.center_lat, lng: burbank.center_lng
    )
    obs_dubious.update_columns(
      location_lat: nybg.center_lat, location_lng: nybg.center_lng
    )
    assert(obs_dubious.gps_dubious,
           "Burbank GPS on an NYBG-labeled obs should be dubious")

    # Must not leak into a California search via the (wrong) GPS.
    assert_not_includes(
      Observation.in_box(**cal_box).map(&:id), obs_dubious.id,
      "gps_dubious obs must not match a California in_box search " \
      "via its out-of-box GPS"
    )

    # Still reachable via an NYBG-box search — the label is trusted.
    assert_includes(
      Observation.in_box(**nybg_box).map(&:id), obs_dubious.id,
      "gps_dubious obs should still match in_box when the labeled " \
      "location center falls in the search box"
    )
  end

  def test_scope_in_box_with_taxon
    args = { north: "36.2718",
             south: "29.852",
             east: "-82.92729999999999",
             west: "-96.3512" }
    obs = Observation.names(lookup: names(:coprinus)).in_box(**args)
    assert_not(obs.count.negative?)
  end

  def test_scope_in_box_over_dateline_with_taxon
    args = { north: "36.2718",
             south: "29.852",
             east: "-82.92729999999999",
             west: "9.3512" }
    obs = Observation.names(lookup: names(:coprinus)).in_box(**args)
    assert_not(obs.count.negative?)
  end

  def test_scope_in_box_with_taxon_vague
    args = { vague: 1,
             north: "36.2718",
             south: "29.852",
             east: "-82.92729999999999",
             west: "-96.3512" }
    obs = Observation.names(lookup: names(:coprinus)).in_box(**args)
    assert_not(obs.count.negative?)
  end

  def test_scope_in_box_over_dateline_with_taxon_vague
    args = { vague: 1,
             north: "36.2718",
             south: "29.852",
             east: "-82.92729999999999",
             west: "9.3512" }
    obs = Observation.names(lookup: names(:coprinus)).in_box(**args)
    assert_not(obs.count.negative?)
  end

  def test_scope_not_in_box
    obs_with_burbank_geoloc = observations(:unknown_with_lat_lng)
    obss_not_in_cal_box = Observation.not_in_box(**cal_box)
    obss_not_in_nybg_box = Observation.not_in_box(**nybg_box)

    quito_obs =
      Observation.create!(
        user: rolf,
        lat: -0.1865944,
        lng: -78.4305382,
        where: "Quito, Ecuador"
      )
    obss_not_in_ecuador_box = Observation.not_in_box(**ecuador_box)

    wrangel_obs =
      Observation.create!(
        user: rolf,
        lat: (wrangel.north + wrangel.south) / 2,
        lng: (wrangel.east + wrangel.west) / 2 + wrangel.west,
        where: "Wrangel Island, Russia"
      )
    minimal_unknown_obs = observations(:minimal_unknown_obs)
    obss_not_in_wrangel_box = Observation.not_in_box(**wrangel_box)

    # Tests are comparing IDs so the results are legible in the event of failure
    # boxes not straddling 180 deg
    assert_not_includes(obss_not_in_cal_box.map(&:id),
                        obs_with_burbank_geoloc.id)
    assert_not_includes(obss_not_in_ecuador_box.map(&:id), quito_obs.id)
    assert_includes(obss_not_in_nybg_box.map(&:id), obs_with_burbank_geoloc.id)
    assert_includes(obss_not_in_cal_box.map(&:id), minimal_unknown_obs.id,
                    "Observation without lat/lon should not be in box")

    # box straddling 180 deg
    assert_not_includes(obss_not_in_wrangel_box.map(&:id), wrangel_obs.id)
    assert_includes(obss_not_in_wrangel_box.map(&:id),
                    obs_with_burbank_geoloc.id)

    assert_equal(
      Observation.count,
      Observation.not_in_box(**tiny_box).count,
      "All Observations should be excluded from a tiny box in middle of nowhere"
    )

    # invalid arguments
    all_observations_count = Observation.count
    assert_equal(
      all_observations_count,
      Observation.not_in_box(**missing_west_box).count,
      "All Observations should be excluded from a box with missing boundary"
    )
    assert_equal(
      all_observations_count,
      Observation.not_in_box(**outta_bounds_box).count,
      "All Observations should be excluded from a box with an out-of-bounds arg"
    )
    assert_equal(
      all_observations_count,
      Observation.not_in_box(**north_souther_than_south_box).count,
      "All Observations should be excluded from box whose N < S"
    )
  end

  def test_scope_is_collection_location
    assert_includes(Observation.is_collection_location,
                    observations(:minimal_unknown_obs))
    assert_not_includes(Observation.is_collection_location,
                        observations(:displayed_at_obs))
  end

  def test_scope_has_notes_field
    assert_includes(Observation.has_notes_field("substrate"),
                    observations(:substrate_notes_obs))
    obs_substrate_in_plain_text =
      Observation.create!(notes: "The substrate is wood",
                          user: rolf)
    assert_not_includes(Observation.has_notes_field("substrate"),
                        obs_substrate_in_plain_text)
    assert_empty(Observation.has_notes_field(ARBITRARY_SHA))
    # A field name carrying a quote goes down the quoted-key branch.
    assert_empty(Observation.has_notes_fields(%(od"d)))
  end

  def test_scope_by_activity
    logged = Observation.by_activity.where.not(rss_log_id: nil)

    assert_includes(logged, observations(:coprinus_comatus_obs))
  end

  # Whether an observation can be put on a map: a Location or a
  # point of its own is enough.
  def test_scope_mappable
    assert_includes(Observation.mappable,
                    observations(:minimal_unknown_obs))
    nowhere = Observation.create!(user: rolf, when: Time.zone.today,
                                  where: "Somewhere, Earth")

    assert_not_includes(Observation.mappable, nowhere)
    assert_includes(Observation.unmappable, nowhere)
    assert_not_includes(Observation.unmappable,
                        observations(:minimal_unknown_obs))
  end

  def test_scope_has_notes_fields_finds_quotes_and_backslashes
    quoted = %(Wet_"fresh"_weight)
    slashed = 'a\b'
    notes = { quoted.to_sym => "3 g", slashed.to_sym => "z" }
    obs = Observation.create!(notes: notes, user: rolf)

    assert_includes(Observation.has_notes_fields(quoted), obs)
    assert_includes(Observation.has_notes_fields([slashed]), obs)
    assert_includes(Observation.has_notes_field(quoted), obs)
  end

  def test_scope_has_notes_fields_matches_underscores_literally
    obs = Observation.create!(notes: { WetXfresh: "3 g" }, user: rolf)

    assert_not_includes(Observation.has_notes_fields("Wet_fresh"), obs)
  end

  # Two Observations in one Occurrence and one in none; only `first`
  # carries a value, so the Occurrence matches as a whole.
  def occurrence_scope_fixtures
    first = Observation.create!(user: rolf)
    second = Observation.create!(user: rolf)
    lone = Observation.create!(user: rolf)
    occurrence = Occurrence.create!(user: rolf, primary_observation: first)
    [first, second].each do |obs|
      obs.update_columns(occurrence_id: occurrence.id)
    end
    Observation.where(id: [first, second, lone]).
      update_all(collector: "", collector_user_id: nil, lat: nil)
    [first, second, lone]
  end

  def assert_occurrence_scope(scope, *, first:, second:, lone:)
    matches = Observation.send(scope, *)
    others = Observation.where.not(id: matches.select(:id))

    [first, second].each { |obs| assert_includes(matches, obs) }
    assert_includes(others, lone)
    assert_not_includes(matches, lone)
  end

  def test_occurrence_scopes_match_the_whole_group
    first, second, lone = occurrence_scope_fixtures
    first.update_columns(lat: 45, lng: -120, gps_hidden: true,
                         notes: { Substrate: "wood" })
    slip_photo = images(:commercial_inquiry_image)
    first.images << slip_photo
    FieldSlipExtract.create!(image: slip_photo, user: rolf, provider: "gemini",
                             model: "m", status: "complete",
                             data: { "fields" => { "Collector" => "Rolf" } })
    first.sequences.create!(user: rolf, locus: "ITS", bases: "ACGT")
    ObservationHerbariumRecord.create!(
      observation: first,
      herbarium_record: herbarium_records(:interesting_unknown)
    )

    first.update_columns(thumb_image_id: images(:in_situ_image).id)
    Observation.where(id: [second, lone]).update_all(thumb_image_id: nil)

    [:occurrence_has_lat_lng, :occurrence_has_slip_collector,
     :occurrence_has_images,
     :occurrence_has_sequences, :occurrence_has_herbarium_records].
      each do |scope|
      assert_occurrence_scope(scope, first:, second:, lone:)
      assert_includes(Observation.send(scope, false), lone)
      assert_not_includes(Observation.send(scope, false), second)
    end
    assert_occurrence_scope(:occurrence_has_notes_fields, "Substrate",
                            first:, second:, lone:)
    lacking = Observation.occurrence_lacks_notes_fields("Substrate")
    assert_includes(lacking, lone)
    assert_not_includes(lacking, second)
  end

  # A group has a specific site when any member has GPS or sits at a
  # specific-site Location; a member with no Location has neither.
  def test_occurrence_has_specific_site
    first, second, lone = occurrence_scope_fixtures
    vague = locations(:burbank)
    vague.update_column(:box_area, 5000)
    county = locations(:albion)
    county.update_column(:name, "Albion, Mendocino Co., California, USA")
    Observation.where(id: [first, lone]).update_all(location_id: vague.id)
    second.update_columns(location_id: county.id)

    assert_occurrence_scope(:occurrence_has_specific_site,
                            first:, second:, lone:)

    second.update_columns(location_id: nil)
    assert_includes(Observation.occurrence_has_specific_site(false), first)
  end

  # An empty or nil value is not a filled notes field.
  def test_scope_with_filled_notes_fields
    filled = Observation.create!(notes: { Substrate: "wood" }, user: rolf)
    empty = Observation.create!(notes: { Substrate: "" }, user: rolf)
    nil_value = Observation.create!(notes: { Substrate: nil, Habit: "x" },
                                    user: rolf)
    found = Observation.with_filled_notes_fields("Substrate")

    assert_includes(found, filled)
    assert_not_includes(found, empty)
    assert_not_includes(found, nil_value)
  end

  def test_scope_lacks_notes_fields
    with_both = Observation.create!(notes: { Substrate: "wood", Habit: "x" },
                                    user: rolf)
    with_one = Observation.create!(notes: { Habit: "x" }, user: rolf)
    without = Observation.create!(user: rolf)

    lacking = Observation.lacks_notes_fields("Substrate")
    assert_not_includes(lacking, with_both)
    assert_includes(lacking, with_one)
    assert_includes(lacking, without)

    lacking_both = Observation.lacks_notes_fields(%w[Substrate Habit])
    assert_not_includes(lacking_both, with_one)
    assert_includes(lacking_both, without)
    assert_nil(Observation.lacks_notes_fields([]).to_sql[/LIKE/])
  end

  def test_scope_has_sequences
    assert_includes(Observation.has_sequences,
                    observations(:genbanked_obs))
    assert_not_includes(Observation.has_sequences,
                        observations(:minimal_unknown_obs))
  end

  def test_scope_has_field_slips
    # minimal_unknown_obs has field_slip_one in fixtures
    assert_includes(Observation.has_field_slips(true),
                    observations(:minimal_unknown_obs))
    # coprinus_comatus_obs has no field slips
    assert_not_includes(Observation.has_field_slips(true),
                        observations(:coprinus_comatus_obs))

    # Test false - should return observations WITHOUT field slips
    assert_includes(Observation.has_field_slips(false),
                    observations(:coprinus_comatus_obs))
    assert_not_includes(Observation.has_field_slips(false),
                        observations(:minimal_unknown_obs))
  end

  def test_scope_has_occurrence
    obs1 = observations(:detailed_unknown_obs)
    obs2 = observations(:amateur_obs)
    non_occ_obs = observations(:coprinus_comatus_obs)
    single_occ_obs = observations(:minimal_unknown_obs)

    # Create a multi-observation occurrence
    occ = Occurrence.create!(user: obs1.user,
                             primary_observation: obs1,
                             has_specimen: true)
    obs1.update!(occurrence: occ)
    obs2.update!(occurrence: occ)

    results = Observation.has_occurrence
    assert_includes(results, obs1,
                    "Primary in multi-obs occurrence should be included")
    assert_includes(results, obs2,
                    "Non-primary in multi-obs occurrence should be included")
    assert_not_includes(results, non_occ_obs,
                        "Obs without occurrence should not be included")
    assert_not_includes(results, single_occ_obs,
                        "Single-obs occurrence should not count")

    results_no = Observation.has_occurrence(false)
    assert_includes(results_no, non_occ_obs)
    assert_includes(results_no, single_occ_obs,
                    "Single-obs occurrence should be in 'no' results")
    assert_not_includes(results_no, obs1)
    assert_not_includes(results_no, obs2)
  end

  def test_scope_has_specimen_coalesce
    # Create occurrence with has_specimen: true for obs without specimen
    obs1 = observations(:peltigera_obs) # specimen: false
    obs2 = observations(:peltigera_mary_obs) # specimen: false
    occ = Occurrence.create!(user: obs1.user,
                             primary_observation: obs1,
                             has_specimen: true)
    obs1.update!(occurrence: occ)
    obs2.update!(occurrence: occ)

    # Occurrence has_specimen overrides individual specimen flag
    assert_includes(Observation.has_specimen, obs1,
                    "COALESCE should use occurrence has_specimen")
    assert_includes(Observation.has_specimen, obs2,
                    "COALESCE should use occurrence has_specimen")

    # Obs without occurrence uses its own specimen flag
    coprinus = observations(:coprinus_comatus_obs)
    assert_includes(Observation.has_specimen, coprinus)
    assert_not_includes(Observation.has_specimen(false), coprinus)
  end

  def test_scope_has_collection_numbers
    # minimal_unknown_obs has minimal_unknown_coll_num in fixtures
    assert_includes(Observation.has_collection_numbers(true),
                    observations(:minimal_unknown_obs))
    # peltigera_obs has no collection numbers
    assert_not_includes(Observation.has_collection_numbers(true),
                        observations(:peltigera_obs))

    # Test false - should return observations WITHOUT collection numbers
    assert_includes(Observation.has_collection_numbers(false),
                    observations(:peltigera_obs))
    assert_not_includes(Observation.has_collection_numbers(false),
                        observations(:minimal_unknown_obs))
  end

  def test_scope_has_comments
    # minimal_unknown_obs has comments in fixtures
    assert_includes(Observation.has_comments,
                    observations(:minimal_unknown_obs))
    # unlisted_rolf_obs has no comments
    assert_not_includes(Observation.has_comments,
                        observations(:unlisted_rolf_obs))

    # Test false - should return observations WITHOUT comments
    assert_includes(Observation.has_comments(false),
                    observations(:unlisted_rolf_obs))
    assert_not_includes(Observation.has_comments(false),
                        observations(:minimal_unknown_obs))
  end

  def test_scope_has_sequences_false
    assert_includes(Observation.has_sequences(false),
                    observations(:minimal_unknown_obs))
    assert_not_includes(Observation.has_sequences(false),
                        observations(:genbanked_obs))
  end

  def test_scope_confidence
    assert_includes(Observation.confidence(0, 0),
                    observations(:minimal_unknown_obs))
    assert_includes(Observation.confidence(0),
                    observations(:minimal_unknown_obs))
    assert_includes(Observation.confidence(0, 1),
                    observations(:minimal_unknown_obs))
    assert_includes(Observation.confidence(2.4, 3),
                    observations(:peltigera_obs))
    assert_includes(Observation.confidence([2.4, 3]), # array
                    observations(:peltigera_obs))
    assert_equal(Observation.count, Observation.confidence(-3, 3).count)
    # A range topping out at "As If!" takes in everything voted
    # against and nothing voted for.
    Observation.confidence(-3, 0).each do |obs|
      assert(obs.vote_cache <= 0,
             "vote_cache should be <= 0, got #{obs.vote_cache}")
    end
    assert_empty(Observation.confidence(3.1, 3.2))
  end

  def test_scope_confidence_single_value_ranges
    # Single positive values should search for range (next_lower, value]
    # "Promising" (2.0) should match vote_cache > 1.0 AND <= 2.0
    promising_results = Observation.confidence(2.0)
    promising_results.each do |obs|
      assert(obs.vote_cache > 1.0,
             "vote_cache should be > 1.0, got #{obs.vote_cache}")
      assert(obs.vote_cache <= 2.0,
             "vote_cache should be <= 2.0, got #{obs.vote_cache}")
    end

    # Single negative values should search for range [value, next_higher)
    # "Doubtful" (-1.0) should match vote_cache >= -1.0 AND < 0.0
    doubtful_results = Observation.confidence(-1.0)
    doubtful_results.each do |obs|
      assert(obs.vote_cache >= -1.0,
             "vote_cache should be >= -1.0, got #{obs.vote_cache}")
      assert(obs.vote_cache < 0.0,
             "vote_cache should be < 0.0, got #{obs.vote_cache}")
    end

    # "No Opinion" (0.0) should match exactly 0.0
    no_opinion_results = Observation.confidence(0.0)
    no_opinion_results.each do |obs|
      assert_in_delta(0.0, obs.vote_cache, 0.001,
                      "vote_cache should be exactly 0.0")
    end

    # "I'd Call It That" (3.0) should match vote_cache > 2.0 AND <= 3.0
    max_results = Observation.confidence(3.0)
    max_results.each do |obs|
      assert(obs.vote_cache > 2.0,
             "vote_cache should be > 2.0, got #{obs.vote_cache}")
      assert(obs.vote_cache <= 3.0,
             "vote_cache should be <= 3.0, got #{obs.vote_cache}")
    end

    # "As If!" (-3.0) should match vote_cache >= -3.0 AND < -2.0
    min_results = Observation.confidence(-3.0)
    min_results.each do |obs|
      assert(obs.vote_cache >= -3.0,
             "vote_cache should be >= -3.0, got #{obs.vote_cache}")
      assert(obs.vote_cache < -2.0,
             "vote_cache should be < -2.0, got #{obs.vote_cache}")
    end
  end

  def test_scope_confidence_range_searches
    # Range searches should combine lower bound from min with upper bound
    # from max

    # "Promising" (2.0) to "I'd Call It That" (3.0)
    # Should search for vote_cache > 1.0 AND <= 3.0
    promising_to_max = Observation.confidence(2.0, 3.0)
    promising_to_max.each do |obs|
      assert(obs.vote_cache > 1.0,
             "vote_cache should be > 1.0, got #{obs.vote_cache}")
      assert(obs.vote_cache <= 3.0,
             "vote_cache should be <= 3.0, got #{obs.vote_cache}")
    end

    # "Could Be" (1.0) to "Promising" (2.0)
    # Should search for vote_cache > 0.0 AND <= 2.0
    could_be_to_promising = Observation.confidence(1.0, 2.0)
    could_be_to_promising.each do |obs|
      assert(obs.vote_cache > 0.0,
             "vote_cache should be > 0.0, got #{obs.vote_cache}")
      assert(obs.vote_cache <= 2.0,
             "vote_cache should be <= 2.0, got #{obs.vote_cache}")
    end

    # "Not Likely" (-2.0) to "Promising" (2.0)
    # Should search for vote_cache >= -2.0 AND <= 2.0
    not_likely_to_promising = Observation.confidence(-2.0, 2.0)
    not_likely_to_promising.each do |obs|
      assert(obs.vote_cache >= -2.0,
             "vote_cache should be >= -2.0, got #{obs.vote_cache}")
      assert(obs.vote_cache <= 2.0,
             "vote_cache should be <= 2.0, got #{obs.vote_cache}")
    end

    # "Not Likely" (-2.0) to "Doubtful" (-1.0)
    # Should search for vote_cache >= -2.0 AND < 0.0
    not_likely_to_doubtful = Observation.confidence(-2.0, -1.0)
    not_likely_to_doubtful.each do |obs|
      assert(obs.vote_cache >= -2.0,
             "vote_cache should be >= -2.0, got #{obs.vote_cache}")
      assert(obs.vote_cache < 0.0,
             "vote_cache should be < 0.0, got #{obs.vote_cache}")
    end
  end

  # source_credit/external_credit_link were deleted (#4868) -- the
  # tag/args they used to build now live directly at the render call
  # sites (Grid::Box#render_source_credit_inner,
  # Views::Controllers::Observations::Show#render_source_credit).
  # This test covers what's left on the model: source, import_link,
  # source_noteworthy?. Rendered-text coverage for the moved logic is
  # in test/components/grid/box_test.rb
  # (test_enum_source_credit_renders_credit_text,
  # test_external_source_credit_renders_new_tab_link).
  def test_source_credit
    obs = observations(:coprinus_comatus_obs)
    assert_nil(obs.source)
    assert_not(obs.source_noteworthy?)

    obs = observations(:detailed_unknown_obs)
    assert_equal("mo_website", obs.source)

    obs = observations(:amateur_obs)
    assert_equal("mo_api", obs.source)
    assert(obs.source_noteworthy?)

    obs = observations(:imported_inat_obs)
    assert_nil(obs.source)
    link = obs.import_link
    assert_equal(external_links(:imported_inat_obs_inat_link), link)
    assert(obs.source_noteworthy?)
  end

  # reflection? is driven solely by reflected_at (#4214) — an import
  # link alone doesn't lock an obs, so the existing editable backlog
  # stays editable until the resolution engine stamps it.
  def test_reflection_predicate
    obs = observations(:imported_inat_obs)
    assert_not(obs.reflection?,
               "an import without reflected_at is still editable")

    obs.update_column(:reflected_at, Time.zone.now)
    assert(obs.reflection?, "reflected_at present marks a read-only reflection")

    obs.update_column(:reflected_at, nil)
    assert_not(obs.reflection?)
  end

  # Sync is occurrence-wide (#4215): sync_reflections is the set of
  # read-only reflections in the observation's occurrence (an
  # observation with no occurrence is an occurrence of one), and
  # syncable? gates the Sync button on every member's page.
  def test_sync_reflections_and_syncable
    obs = observations(:imported_inat_obs)
    assert_empty(obs.sync_reflections,
                 "an editable import has nothing to sync")
    assert_not(obs.syncable?)

    obs.update_column(:reflected_at, Time.zone.now)
    assert_equal([obs], obs.sync_reflections,
                 "a standalone reflection is an occurrence of one")
    assert(obs.syncable?)

    # Grouped into an occurrence, every member sees the reflections.
    primary = observations(:minimal_unknown_obs)
    [primary, obs].each { |o| o.update_column(:occurrence_id, nil) }
    occ = Occurrence.create!(user: primary.user,
                             primary_observation: primary)
    primary.update!(occurrence: occ)
    obs.update!(occurrence: occ)

    assert_equal([obs], primary.reload.sync_reflections,
                 "a non-reflection member sees the occurrence's reflections")
    assert(primary.syncable?,
           "every member of an occurrence with a reflection is syncable")
  end

  def test_last_synced_at_is_the_occurrences_latest_sync
    obs = observations(:imported_inat_obs)
    obs.update_column(:reflected_at, Time.zone.now)
    assert_nil(obs.last_synced_at, "an unsynced reflection has no sync time")

    primary = observations(:minimal_unknown_obs)
    [primary, obs].each { |o| o.update_column(:occurrence_id, nil) }
    occ = Occurrence.create!(user: primary.user,
                             primary_observation: primary)
    primary.update!(occurrence: occ)
    obs.update!(occurrence: occ)
    synced_at = 1.hour.ago.change(usec: 0)
    obs.import_link.update_column(:last_synced_at, synced_at)

    assert_equal(synced_at, primary.reload.last_synced_at,
                 "every member reports the occurrence's sync time")
  end

  # ----- Coverage gap tests for app/models/observation.rb -----

  # field_slip= is a no-op when the slip arg is nil — the early
  # return at line 219 avoids touching the obs's occurrence.
  def test_field_slip_setter_with_nil_is_no_op
    obs = observations(:minimal_unknown_obs)
    starting_occurrence = obs.occurrence
    assert_not_nil(starting_occurrence,
                   "fixture should still have an occurrence")
    obs.field_slip = nil
    assert_equal(starting_occurrence, obs.occurrence,
                 "Setting field_slip to nil should not alter occurrence")
  end

  # A reflection's Edit-companion sits in an occurrence with no slip.
  # A new slip lands on that occurrence, so the reflection stays under
  # it, instead of a second occurrence being built around the
  # companion alone (which dissolved the shared one -- obs 670589).
  def test_field_slip_setter_adopts_slipless_occurrence
    companion = observations(:coprinus_comatus_obs)
    reflection = observations(:minimal_unknown_obs)
    [companion, reflection].each { |o| o.update_column(:occurrence_id, nil) }
    shared = Occurrence.create!(user: companion.user,
                                primary_observation: companion)
    [companion, reflection].each { |o| o.update!(occurrence: shared) }
    slip = field_slips(:field_slip_no_obs)
    assert_nil(slip.occurrence, "premise: slip has no occurrence")

    companion.field_slip = slip
    companion.save!

    assert_equal(shared.id, companion.reload.occurrence_id)
    assert_equal(slip.id, shared.reload.field_slip_id)
    assert_equal(shared.id, reflection.reload.occurrence_id)
  end

  # An occurrence that already carries a slip keeps it: a different
  # new slip still moves the observation into a separate occurrence.
  def test_field_slip_setter_leaves_occurrence_that_has_a_slip
    obs = observations(:coprinus_comatus_obs)
    other = observations(:minimal_unknown_obs)
    [obs, other].each { |o| o.update_column(:occurrence_id, nil) }
    old_slip = FieldSlip.find_or_create_by_code("EOL-7777", obs.user)
    taken = Occurrence.create!(user: obs.user, primary_observation: other,
                               field_slip: old_slip)
    [obs, other].each { |o| o.update!(occurrence: taken) }
    slip = field_slips(:field_slip_no_obs)

    obs.field_slip = slip
    obs.save!

    assert_not_equal(taken.id, obs.reload.occurrence_id)
    assert_equal(slip.id, obs.occurrence.field_slip_id)
    assert_equal(old_slip.id, taken.reload.field_slip_id)
    assert_equal(taken.id, other.reload.occurrence_id)
  end

  # destroy_orphaned_collection_numbers wipes any collection_number
  # that was attached to only this obs (line 312). Called directly
  # rather than via obs.destroy because the dependent: :destroy on
  # observation_collection_numbers fires first in callback order
  # and would empty col_num.observations before the predicate runs.
  def test_destroy_orphaned_collection_numbers_destroys_only_orphans
    obs = observations(:minimal_unknown_obs)
    sole_coll_num = obs.collection_numbers.first
    assert_equal([obs], sole_coll_num.observations,
                 "Need a coll_num attached only to this obs")

    obs.destroy_orphaned_collection_numbers
    assert_nil(CollectionNumber.find_by(id: sole_coll_num.id),
               "Orphaned collection_number should be destroyed")
  end

  # when_str returns the formatted self.when when the @when_str
  # ivar hasn't been set (line 478).
  def test_when_str_falls_back_to_formatted_when
    obs = observations(:minimal_unknown_obs)
    assert_equal(obs.when.strftime("%Y-%m-%d"), obs.when_str)
  end

  # other_notes reads the "Other" key and other_notes= writes
  # through it. The setter only round-trips reliably when notes is
  # already a populated Hash: on a fresh record, `notes[key] = val`
  # doesn't persist, since the serialize-coder returns a fresh hash
  # on each read until something is written through `notes=`.
  #
  # Regression: #notes returning a bare Hash instead of NotesHash
  # would pass every other test silently, but would break the
  # Literal-typed props NotesHash exists to enable.
  def test_notes_returns_a_notes_hash
    assert_instance_of(NotesHash, observations(:detailed_unknown_obs).notes)
  end

  def test_other_notes_getter_and_setter
    populated = observations(:detailed_unknown_obs)
    assert_equal(populated.notes[Observation.other_notes_key],
                 populated.other_notes,
                 "Getter should return notes[other_notes_key]")
    populated.other_notes = "Updated"
    assert_equal("Updated", populated.other_notes,
                 "Setter should round-trip on a populated hash")

    fresh = Observation.new
    assert_nil(fresh.other_notes,
               "Getter on fresh obs returns nil (notes is empty hash)")
    # Cover the setter's `self.notes ||= {}` branch on a fresh obs.
    # The mutation won't persist (see method comment) but the line runs.
    assert_nothing_raised { fresh.other_notes = "Hello" }
  end

  # unique_format_name swallows StandardError from the name
  # call and returns "".
  def test_unique_format_name_swallows_errors
    obs = observations(:minimal_unknown_obs)
    obs.stub(:name, nil) do
      assert_equal("", obs.unique_format_name(users(:rolf)),
                   "Should swallow NoMethodError on nil name")
    end
  end

  # turn_off_specimen_if_no_more_records clears specimen only when
  # every record-bearing association is empty AND there is no
  # field_slip (lines 942-945 are the cascading guards).
  def test_turn_off_specimen_if_no_more_records
    # The obs starts with collection_numbers, herbarium_records,
    # and a field_slip → guard returns early, specimen unchanged.
    obs = observations(:detailed_unknown_obs)
    obs.update!(specimen: true)
    obs.turn_off_specimen_if_no_more_records
    assert(obs.reload.specimen, "Should not clear when records remain")

    # Strip every record-like association so the early-return
    # guards on lines 940-943 all pass.
    obs.collection_numbers.clear
    obs.herbarium_records.clear
    obs.sequences.destroy_all
    obs.update!(occurrence: nil)
    obs.turn_off_specimen_if_no_more_records
    assert_not(obs.reload.specimen,
               "Should clear specimen once all record assocs gone")
  end

  # notify_species_lists logs :log_observation_destroyed2 on each
  # SpeciesList the obs belonged to (line 1025). Called directly:
  # via obs.destroy the species_list_observations cascade fires
  # first (declared earlier in the class), emptying obs.species_lists
  # before the notify_species_lists callback runs.
  def test_notify_species_lists_logs_destruction
    obs = observations(:minimal_unknown_obs)
    spl = obs.species_lists.first
    assert_not_nil(spl, "Need a fixture obs that's in a species_list")

    obs.notify_species_lists
    assert_match(/log_observation_destroyed2/, spl.reload.rss_log.notes,
                 "SpeciesList rss_log should record the destruction")
  end

  # announce_consensus_change pushes interested users and removes
  # explicitly-uninterested ones (lines 1186-1189).
  def test_announce_consensus_change_uses_interest_state
    obs = observations(:coprinus_comatus_obs)
    NameTracker.all.map(&:destroy)
    Interest.create!(target: obs, user: mary,    state: true)
    Interest.create!(target: obs, user: dick,    state: false)
    Interest.create!(target: obs, user: katrina, state: true)

    old_name = obs.name
    new_name = names(:agaricus_campestris)
    assert_enqueued_jobs(2) do
      obs.announce_consensus_change(old_name, new_name, rolf)
    end
    # Mary (state=true) and Katrina (state=true) get notified;
    # Dick (state=false) does not. Sender (rolf) is excluded.
  end

  # user_log_consensus_change emits :log_consensus_created when
  # there was no prior consensus name (line 1251).
  def test_user_log_consensus_change_with_nil_old_name_logs_created
    obs = observations(:minimal_unknown_obs)
    new_name = names(:agaricus_campestris)
    obs.user_log_consensus_change(nil, new_name, rolf)
    assert_match(/log_consensus_created/, obs.rss_log.notes)
  end

  # check_altitude is unreachable through the normal alt= setter
  # because the `t.integer "alt"` column coerces unparseable
  # strings to 0 before parse_altitude ever sees them. Stub
  # parse_altitude to nil during validation to exercise line 1375
  # for coverage; if the column type ever changes, remove the stub
  # and the test still passes (and a real test_setter case can be
  # added).
  def test_check_altitude_rejects_unparseable_alt
    obs = observations(:minimal_unknown_obs)
    obs.alt = 100
    Location.stub(:parse_altitude, nil) do
      assert_not(obs.valid?, "Should fail validation when parse returns nil")
    end
    assert_not_empty(obs.errors[:alt])
  end

  def test_hidden_location
    create_new_objects
    assert_false(@cc_obs.gps_hidden)
    @cc_obs.location = locations(:loc_hidden)
    @cc_obs.save
    @cc_obs.reload
    assert(@cc_obs.gps_hidden)
  end

  # Test for issue #3770 - cache location center coordinates on observations
  def test_cache_location_center_coordinates
    create_new_objects

    # Test small location (box_area <= threshold): coordinates should be cached
    small_loc = locations(:albion)
    assert(small_loc.box_area <= MO.obs_location_max_area,
           "Test location should be small (box_area <= threshold)")
    assert_not_nil(small_loc.center_lat)
    assert_not_nil(small_loc.center_lng)

    @cc_obs.location = small_loc
    @cc_obs.save!
    @cc_obs.reload

    assert_equal(small_loc.center_lat, @cc_obs.location_lat,
                 "Small location: coordinates should be cached")
    assert_equal(small_loc.center_lng, @cc_obs.location_lng,
                 "Small location: coordinates should be cached")
  end

  def test_cache_location_coordinates_large_location
    create_new_objects

    # Test large location (box_area > threshold): coordinates should be nil
    large_loc = locations(:unknown_location)
    assert(large_loc.box_area > MO.obs_location_max_area,
           "Test location should be large (box_area > threshold)")

    @cc_obs.location = large_loc
    @cc_obs.save!
    @cc_obs.reload

    assert_nil(@cc_obs.location_lat,
               "Large location: coordinates should be nil")
    assert_nil(@cc_obs.location_lng,
               "Large location: coordinates should be nil")
  end

  def test_cache_location_coordinates_clears_when_removed
    create_new_objects

    # First assign a location
    loc = locations(:albion)
    @cc_obs.location = loc
    @cc_obs.save!
    @cc_obs.reload

    assert_equal(loc.center_lat, @cc_obs.location_lat)
    assert_equal(loc.center_lng, @cc_obs.location_lng)

    # Then remove the location
    @cc_obs.location = nil
    @cc_obs.save!
    @cc_obs.reload

    assert_nil(@cc_obs.location_lat,
               "Removing location should clear cached coordinates")
    assert_nil(@cc_obs.location_lng,
               "Removing location should clear cached coordinates")
  end

  # The region scope matches the `where` column, so a `where` that
  # disagrees with the attached Location takes the observation out of
  # its own region.
  def test_where_follows_the_location_when_it_is_written_on_its_own
    obs = observations(:minimal_unknown_obs)
    loc = locations(:albion)
    obs.update!(location: loc)

    obs.update!(where: "Earth")

    assert_equal(loc.name, obs.reload.where,
                 "an attached Location's name is what `where` holds")
    assert(Observation.region("California, USA").exists?(id: obs.id),
           "the observation should be in the region it sits in")
  end

  def test_free_text_where_is_kept_when_no_location_is_attached
    obs = observations(:minimal_unknown_obs)
    obs.update!(location: nil, where: "Somewhere Not In MO, Someplace")

    assert_nil(obs.reload.location_id)
    assert_equal("Somewhere Not In MO, Someplace", obs.where,
                 "free text should survive with no Location to defer to")
  end

  # --- Collector identity (#4211) ---

  def new_collector_obs(**attrs)
    Observation.create!({ user: mary, when: Time.zone.now,
                          where: "Anywhere", name: names(:fungi) }.merge(attrs))
  end

  def test_collector_defaults_to_creator
    obs = new_collector_obs
    assert_equal(mary.unique_text_name, obs.collector)
    assert_equal(mary.id, obs.collector_user_id)
    assert_not(obs.collector_differs_from_creator?)
  end

  def test_collector_matching_creator_sets_fk
    obs = new_collector_obs(collector: mary.unique_text_name)
    assert_equal(mary.id, obs.collector_user_id)
    assert_not(obs.collector_differs_from_creator?)
  end

  def test_collector_free_text_clears_fk_and_differs
    obs = new_collector_obs(collector: "Jane Forager")
    assert_equal("Jane Forager", obs.collector)
    assert_nil(obs.collector_user_id)
    assert(obs.collector_differs_from_creator?)
  end

  # No collector recorded at all (blank string, nil FK) — e.g. a legacy
  # collector-less obs — does not "differ" from the creator.
  def test_collector_differs_false_when_no_collector_recorded
    obs = new_collector_obs
    obs.update_columns(collector: nil, collector_user_id: nil)
    assert_not(obs.collector_differs_from_creator?)
  end

  def test_collector_unchanged_save_preserves_resolved_fk
    # Simulates a backfilled foray row: collector resolves to a
    # different MO user than the one who entered the record.
    obs = new_collector_obs
    obs.update_columns(collector: rolf.unique_text_name,
                       collector_user_id: rolf.id)
    obs.reload.update!(where: "Somewhere else")
    assert_equal(rolf.id, obs.collector_user_id,
                 "Editing an unrelated field must not clear the collector FK")
    assert(obs.collector_differs_from_creator?)
  end

  def test_collector_textile_links_known_user
    obs = Observation.new(user: mary, collector_user: rolf,
                          collector: rolf.unique_text_name)
    assert_equal(rolf.textile_name, obs.collector_textile)
  end

  def test_collector_textile_plain_string
    obs = Observation.new(user: mary, collector: "Jane Forager")
    assert_equal("Jane Forager", obs.collector_textile)
  end

  def test_collector_textile_blank_when_no_collector
    obs = Observation.new(user: mary, collector: nil)
    assert_nil(obs.collector_textile)
  end

  # Expand-window fallback: column blank, collector still in notes.
  def test_collector_textile_falls_back_to_legacy_note
    obs = Observation.new(user: mary, collector: nil,
                          notes: { Collector: "_user rolf_" })
    assert_equal("_user rolf_", obs.collector_textile)
  end

  def test_is_collector_uses_column_fk
    obs = new_collector_obs(collector: rolf.unique_text_name)
    assert(obs.is_collector?(rolf))
    assert_not(obs.is_collector?(mary))
  end

  # Expand-window fallback: an un-backfilled obs keeps the legacy collector's
  # edit permission via the notes markup.
  def test_is_collector_falls_back_to_legacy_note
    obs = new_collector_obs
    obs.update_columns(collector: nil, collector_user_id: nil,
                       notes: { Collector: "_user rolf_" })
    assert(obs.is_collector?(rolf))
    assert_not(obs.is_collector?(mary))
  end

  def test_collector_unrecorded_field_slip_blank
    obs = observations(:minimal_unknown_obs)
    assert(obs.field_slip_id.present?, "fixture should have a field slip")
    obs.update_columns(collector: nil, collector_user_id: nil)
    assert(obs.collector_unrecorded?)
  end

  def test_collector_unrecorded_false_when_collector_present
    obs = observations(:minimal_unknown_obs)
    obs.update_columns(collector: "Jane Forager", collector_user_id: nil)
    assert_not(obs.collector_unrecorded?)
  end

  def test_collector_unrecorded_false_without_field_slip
    obs = new_collector_obs
    obs.update_columns(collector: nil, collector_user_id: nil)
    assert_nil(obs.field_slip_id)
    assert_not(obs.collector_unrecorded?)
  end

  def test_inat_collector_login
    obs = observations(:minimal_unknown_obs)
    obs.assign_attributes(collector: "outdoor_dad", collector_user_id: nil,
                          reflected_at: Time.zone.now)
    assert_equal("outdoor_dad", obs.inat_collector_login)

    obs.collector = "Jane Forager"
    assert_nil(obs.inat_collector_login, "names are not logins")

    obs.assign_attributes(collector: "outdoor_dad", reflected_at: nil)
    assert_nil(obs.inat_collector_login, "only imports carry iNat logins")

    obs.assign_attributes(reflected_at: Time.zone.now,
                          collector_user_id: rolf.id)
    assert_nil(obs.inat_collector_login, "a linked MO user wins")
  end

  def test_build_observation_skips_collector_default
    obs = Observation.build_observation(
      locations(:burbank), names(:fungi), {}, Time.zone.now, mary
    )
    assert_nil(obs.collector,
               "field-slip-built obs must not auto-claim the recorder")
    assert_nil(obs.collector_user_id)
  end

  def test_collector_attrs_user
    attrs = Observation.collector_attrs(rolf)
    assert_equal(rolf.unique_text_name, attrs[:collector])
    assert_equal(rolf.id, attrs[:collector_user_id])
  end

  def test_collector_attrs_string_and_nil
    assert_equal({ collector: "Jane Forager" },
                 Observation.collector_attrs("Jane Forager"))
    assert_equal({}, Observation.collector_attrs(""))
    assert_equal({}, Observation.collector_attrs(nil))
  end

  # --- resolve_collector (shared edit/import/migration resolver) ---

  def test_resolve_collector_blank
    assert_equal({ collector: nil, collector_user_id: nil },
                 Observation.resolve_collector("  "))
    assert_equal({ collector: nil, collector_user_id: nil },
                 Observation.resolve_collector(nil))
  end

  def test_resolve_collector_user_markup
    # "_user <ref>_" markup resolves to the MO user (Joe's edit-form case)
    # and normalizes the display string to the user's unique_text_name.
    assert_equal(Observation.collector_attrs(mary),
                 Observation.resolve_collector("_user mary_"))
    assert_equal(Observation.collector_attrs(rolf),
                 Observation.resolve_collector("_user Rolf Singer_"))
  end

  def test_resolve_collector_bare_login_and_name
    assert_equal(Observation.collector_attrs(mary),
                 Observation.resolve_collector("mary"))
    assert_equal(Observation.collector_attrs(rolf),
                 Observation.resolve_collector("Rolf Singer"))
  end

  # A "Name (login)" unique_text_name (no FK, e.g. field-slip redirect into
  # the new-obs form) links to that user, not just owner/existing. See #4499.
  def test_resolve_collector_unique_text_name_of_other_user
    assert_equal(Observation.collector_attrs(rolf),
                 Observation.resolve_collector(rolf.unique_text_name,
                                               owner: mary))
  end

  def test_resolve_collector_owner_match
    # The owner's login / name / unique_text_name all link to the owner.
    [mary.login, mary.name, mary.unique_text_name].each do |str|
      assert_equal(Observation.collector_attrs(mary),
                   Observation.resolve_collector(str, owner: mary), str)
    end
  end

  def test_resolve_collector_inat_username_only_when_enabled
    inat = users(:mary).inat_username
    assert_equal(Observation.collector_attrs(mary),
                 Observation.resolve_collector(inat, match_inat: true))
    # Without the flag, an iNat username is just free text.
    assert_equal({ collector: inat, collector_user_id: nil },
                 Observation.resolve_collector(inat, match_inat: false))
  end

  def test_resolve_collector_free_text
    assert_equal({ collector: "Jane Forager", collector_user_id: nil },
                 Observation.resolve_collector("Jane Forager"))
  end

  def test_resolve_collector_preserves_existing_link
    # A string that names neither owner nor a findable user, but matches the
    # already-linked user's unique_text_name, preserves that link (an
    # autocomplete selection or a backfilled-claimed identity).
    assert_equal(Observation.collector_attrs(rolf),
                 Observation.resolve_collector(rolf.unique_text_name,
                                               owner: mary, existing: rolf))
  end

  # --- edit-form save path (reconcile_collector_user) ---

  def test_edit_collector_markup_links_user
    obs = new_collector_obs
    obs.update!(collector: "_user Rolf Singer_")
    assert_equal(rolf.id, obs.collector_user_id)
    assert_equal(rolf.unique_text_name, obs.collector)
    assert(obs.collector_differs_from_creator?)
  end

  def test_edit_collector_bare_login_links_user
    obs = new_collector_obs
    obs.update!(collector: "rolf")
    assert_equal(rolf.id, obs.collector_user_id)
    assert_equal(rolf.unique_text_name, obs.collector)
  end

  def test_edit_collector_unknown_stays_free_text
    obs = new_collector_obs
    obs.update!(collector: "Jane Forager")
    assert_nil(obs.collector_user_id)
    assert_equal("Jane Forager", obs.collector)
  end

  # Reconcile also fires when only collector_user_id changes, so a FK that
  # is inconsistent with the (free-text) collector string is corrected
  # rather than persisted. See #4499.
  def test_edit_collector_user_id_change_reconciles_against_string
    obs = new_collector_obs
    obs.update_columns(collector: "Jane Forager", collector_user_id: nil)
    obs.update!(collector_user_id: rolf.id)
    assert_nil(obs.reload.collector_user_id,
               "inconsistent FK reconciled away from the free-text string")
  end

  # ---- display_notes / shows_merged_notes? -------------------------

  # The primary of a multi-member occurrence renders the per-key merge
  # across the occurrence (surfacing sibling notes); everyone else shows
  # their own notes untouched.
  def test_display_notes_merges_only_for_the_primary
    primary, sibling = build_notes_occurrence(
      { Cap: "red" }, { Substrate: "wood" }
    )

    assert(primary.shows_merged_notes?)
    assert_equal("red", primary.display_notes[:Cap])
    assert_equal("wood", primary.display_notes[:Substrate]) # inherited

    assert_not(sibling.shows_merged_notes?)
    assert_equal({ Substrate: "wood" }, sibling.display_notes.to_h)
  end

  def test_display_notes_returns_own_when_not_in_occurrence
    obs = observations(:minimal_unknown_obs)
    obs.update_column(:occurrence_id, nil)
    obs.update!(notes: { Cap: "red" })

    assert_not(obs.shows_merged_notes?)
    assert_equal({ Cap: "red" }, obs.display_notes.to_h)
  end

  def test_display_notes_not_merged_for_single_member_occurrence
    obs = observations(:minimal_unknown_obs)
    obs.update_column(:occurrence_id, nil)
    obs.update!(notes: { Cap: "red" })
    occ = Occurrence.create!(user: rolf, primary_observation: obs)
    obs.update!(occurrence: occ)

    assert_not(obs.shows_merged_notes?)
  end

  def test_define_a_location_updates_matching_observations
    obs = observations(:minimal_unknown_obs)
    obs.update_columns(where: "Deadlock Test Town, USA", location_id: nil)
    loc = locations(:albion)

    Observation.define_a_location(loc, "Deadlock Test Town, USA")

    obs.reload
    assert_equal(loc.id, obs.location_id)
    assert_equal(loc.name, obs.where)
  end

  def test_define_a_location_retries_once_on_deadlock
    calls = 0
    relation = Object.new
    relation.define_singleton_method(:update_all) do |*_args|
      calls += 1
      raise(ActiveRecord::Deadlocked) if calls == 1

      1
    end

    Observation.stub(:where, relation) do
      Observation.define_a_location(locations(:albion), "Nowhere, USA")
    end
    assert_equal(2, calls, "update should be retried after one deadlock")
  end

  def test_define_a_location_reraises_repeated_deadlock
    relation = Object.new
    relation.define_singleton_method(:update_all) do |*_args|
      raise(ActiveRecord::Deadlocked)
    end

    Observation.stub(:where, relation) do
      assert_raises(ActiveRecord::Deadlocked) do
        Observation.define_a_location(locations(:albion), "Nowhere, USA")
      end
    end
  end

  # A save that comes back false used to leave log_updated_at dirty,
  # and `with_lock` refuses a record carrying unsaved changes -- which
  # is how an iNaturalist import's standardization step failed on an
  # Observation that was itself fine (#5850).
  def test_a_failed_log_touch_leaves_the_record_lockable
    obs = observations(:minimal_unknown_obs)
    obs.define_singleton_method(:save) { |*| false }
    logged = nil
    Rails.logger.stub(:warn, ->(message) { logged = message }) do
      obs.log(:log_observation_updated, user: obs.user)
    end

    assert_empty(obs.changed,
                 "a failed cache save should not leave the record dirty")
    assert_match(/log_updated_at save failed/, logged)
    assert_nothing_raised { obs.with_lock { nil } }
  end

  def test_sole_collector_participant_id
    obs = observations(:minimal_unknown_obs)
    andrew = participants(:karwowski_participant)
    sync = Observation::ParticipantSync.new(obs)

    sync.assign!([andrew])
    assert_equal(andrew.id, obs.sole_collector_participant_id)
    sync.assign!([andrew, participants(:rolf_participant)])
    assert_nil(obs.sole_collector_participant_id)
    assert_nil(Observation.new.sole_collector_participant_id)
  end

  def test_collector_attrs_and_id_by_text_for_participants
    andrew = participants(:karwowski_participant)
    rolf_part = participants(:rolf_participant)

    assert_equal({ collector: "Andrew Karwowski", collector_user_id: nil },
                 Observation.collector_attrs(andrew))
    assert_equal(rolf.id,
                 Observation.collector_attrs(rolf_part)[:collector_user_id])
    assert_equal("Andrew Karwowski", Observation.id_by_text(andrew))
    assert_equal(rolf.textile_name, Observation.id_by_text(rolf_part))
    assert_nil(Observation.id_by_text("text"))
  end

  private

  # Build a two-member occurrence from two obs fixtures with the given
  # notes; returns [primary, sibling].
  def build_notes_occurrence(primary_notes, sibling_notes)
    primary = observations(:minimal_unknown_obs)
    sibling = observations(:coprinus_comatus_obs)
    [primary, sibling].each { |obs| obs.update_column(:occurrence_id, nil) }
    primary.update!(notes: primary_notes)
    sibling.update!(notes: sibling_notes)
    occ = Occurrence.create!(user: rolf, primary_observation: primary)
    primary.update!(occurrence: occ)
    sibling.update!(occurrence: occ)
    [primary, sibling]
  end
end
