# frozen_string_literal: true

require("test_helper")
require(Rails.root.join("script/reassign_automatic_inat_imports").to_s)

# Moving what an unattended import created to MO's importer account
# (#5845).
class ReassignAutomaticInatImportsTest < UnitTestCase
  def setup
    super
    @importer = users(:importer)
    @owner = users(:rolf)
    @obs = observations(:minimal_unknown_obs)
    @import = InatImport.create!(user: @owner, project: projects(:eol_project),
                                 inat_username: nil, import_others: true,
                                 state: "Done")
    @obs.update_columns(user_id: @owner.id, inat_import_id: @import.id)
  end

  def run_script(*argv)
    out, _err = capture_io do
      AutomaticInatImportReassignment.new(argv).run
    end
    out
  end

  def test_apply_moves_the_observation_to_the_importer
    run_script("--apply")

    assert_equal(@importer.id, @obs.reload.user_id)
  end

  def test_a_dry_run_writes_nothing_and_says_so
    out = run_script

    assert_equal(@owner.id, @obs.reload.user_id)
    assert_match(/dry run/i, out)
    assert_match(/#{@obs.id}/, out)
  end

  # An Image, Naming, Vote and import ExternalLink of the same import
  # carry the same user, so a half-moved Observation would read as two
  # people's work.
  def test_apply_moves_the_records_hanging_off_the_observation
    image = images(:in_situ_image)
    image.update_columns(user_id: @owner.id)
    @obs.images.push(image)
    naming = Naming.create!(observation: @obs, user: @owner,
                            name: names(:fungi))
    vote = Vote.create!(naming: naming, observation: @obs, user: @owner,
                        value: Vote.maximum_vote)
    link = ExternalLink.create!(user: @owner, target: @obs,
                                external_site: external_sites(:inaturalist),
                                external_id: "4242", relationship: :import)

    run_script("--apply")

    assert_equal(@importer.id, image.reload.user_id)
    assert_equal(@importer.id, naming.reload.user_id)
    assert_equal(@importer.id, vote.reload.user_id)
    assert_equal(@importer.id, link.reload.user_id)
  end

  # A Naming the iNaturalist suggester resolved to a different MO user
  # is that user's, not something the import did on MO's behalf.
  def test_another_users_naming_is_left_alone
    naming = Naming.create!(observation: @obs, user: users(:mary),
                            name: names(:coprinus_comatus))

    run_script("--apply")

    assert_equal(users(:mary).id, naming.reload.user_id)
  end

  # The pass created these and API2 refused each one, so they are
  # leftovers rather than keys their accounts asked for.
  def test_apply_deletes_an_unverified_import_key
    stale = api_keys(:rolf_inat_api_key)
    stale.update!(verified: nil)
    verified = api_keys(:dick_inat_api_key)

    run_script("--apply")

    assert_not(APIKey.exists?(stale.id))
    assert(APIKey.exists?(verified.id),
           "A verified key is somebody's working key")
  end

  def test_a_manual_import_is_left_alone
    @import.update!(inat_username: "someone", import_others: false)

    out = run_script("--apply")

    assert_equal(@owner.id, @obs.reload.user_id)
    assert_match(/nothing to move/i, out)
  end

  def test_an_unknown_argument_aborts
    assert_raises(SystemExit) { run_script("--aply") }
  end

  # An Observation an unattended import created belongs to the importer
  # whoever holds it now, and the dry run names that holder so an
  # operator can stop before moving one somebody took over.
  def test_the_holder_found_is_the_one_reported
    @obs.update_columns(user_id: users(:mary).id)

    out = run_script

    assert_match(/held by user #{users(:mary).id}/, out)
    assert_match(/#{@obs.id}/, out)
  end

  # The state production was left in: the first cycle after the fix
  # deployed moved the import record to the importer, while the
  # Observations it had created stayed with the project's owner. Keying
  # on the record's user found nothing here.
  def test_a_record_already_moved_still_moves_its_observations
    @import.update!(user: @importer)

    run_script("--apply")

    assert_equal(@importer.id, @obs.reload.user_id)
  end

  # A second run reports nothing rather than claiming the work again.
  def test_a_second_run_finds_nothing
    run_script("--apply")

    out = run_script

    assert_match(/nothing to move/i, out)
  end
end
