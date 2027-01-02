# frozen_string_literal: true

require("test_helper")
require(Rails.root.join("script/backfill_participants").to_s)

class BackfillParticipantsTest < UnitTestCase
  def setup
    super
    @own = observations(:minimal_unknown_obs)
    @own.update_columns(collector_user_id: @own.user_id)
    @other = observations(:detailed_unknown_obs)
    @other.update_columns(collector_user_id: dick.id)
    ObservationParticipant.where(observation: [@own, @other]).delete_all
    stub_request(:get, %r{api\.inaturalist\.org/v1/users/}).
      to_return(status: 404)
  end

  def test_dry_run_writes_nothing
    out = run_script

    assert_empty(ObservationParticipant.where(observation: [@own, @other]))
    assert_nil(Participant.find_by(user_id: dick.id))
    assert_includes(out, "Dry run - nothing written.")
  end

  def test_apply_links_collectors_with_their_source
    run_script("--apply")

    own_link = ObservationParticipant.find_by(observation: @own)
    assert_equal(Participant.find_by(user_id: @own.user_id),
                 own_link.participant)
    assert(own_link.owner_default?)
    assert(own_link.collected?)

    other_link = ObservationParticipant.find_by(observation: @other)
    assert_equal(Participant.find_by(user_id: dick.id),
                 other_link.participant)
    assert(other_link.entered?)
  end

  def test_rerun_adds_nothing
    run_script("--apply")
    out = run_script("--apply")

    assert_not_includes(out, "User #{dick.id} ")
    assert_equal(1, ObservationParticipant.where(observation: @other).count)
  end

  def test_apply_links_id_by_notes_naming_a_user
    id_by = observations(:coprinus_comatus_obs)
    id_by.update_column(:notes, { Field_Slip_ID_By: dick.textile_name })
    ObservationParticipant.identified.where(observation: id_by).delete_all

    dry = run_script
    assert_includes(dry, "User #{dick.id} (#{dick.login}): 1 ID By notes")
    assert_empty(ObservationParticipant.identified.where(observation: id_by))

    run_script("--apply")
    link = ObservationParticipant.identified.find_by(observation: id_by)
    assert_equal(Participant.find_by(user_id: dick.id), link.participant)
    assert_predicate(link, :entered?)

    assert_not_includes(run_script("--apply"), "ID By notes to link")
  end

  def test_apply_records_how_each_user_is_written
    ProjectAlias.create!(project: projects(:bolete_project), name: "TDK",
                         target: dick)
    run_script("--apply")

    spellings = Participant.find_by(user_id: dick.id).spellings.map(&:spelling)
    assert_includes(spellings, "dick")
    assert_includes(spellings, "Tricky Dick (dick)")
    assert_includes(spellings, "TDK")
  end

  def test_apply_links_text_that_names_a_user_by_its_letters
    by_handle = observations(:coprinus_comatus_obs)
    by_handle.update_columns(collector: "@Tricky_Dick (iNat)",
                             collector_user_id: nil)
    several = observations(:agaricus_campestris_obs)
    several.update_columns(collector: "Tricky Dick and Rolf Singer",
                           collector_user_id: nil)
    ObservationParticipant.where(observation: [by_handle, several]).delete_all

    assert_includes(run_script, "\"@Tricky_Dick (iNat)\" => User #{dick.id}")
    run_script("--apply")

    assert_users_equal(dick, by_handle.reload.collector_user)
    assert_nil(several.reload.collector_user_id)
  end

  def test_apply_builds_a_participant_from_a_slip_handle
    slips = [observations(:coprinus_comatus_obs),
             observations(:agaricus_campestris_obs)]
    slips.each do |obs|
      obs.update_columns(collector: "Steven Bergey", collector_user_id: nil,
                         notes: { Other_Codes: "inat @mushycarrots 387213088" })
    end
    ObservationParticipant.where(observation: slips).delete_all
    stub_request(:get, %r{v1/users/mushycarrots}).to_return(
      body: { results: [{ login: "mushycarrots",
                          name: "Steven Bergey" }] }.to_json
    )

    assert_includes(run_script, "@mushycarrots => create \"Steven Bergey\"")
    run_script("--apply")

    participant = Participant.find_by(inat_username: "mushycarrots")
    assert_equal("Steven Bergey", participant.name)
    assert_equal([participant],
                 slips.first.observation_participants.map(&:participant))
  end

  def test_progress_and_unknown_args
    with_progress_every(1) do
      _out, err = capture_io { ParticipantBackfill.new(apply: false).run }
      assert_includes(err, "Users,")
    end
    assert_raises(SystemExit) do
      capture_io { ParticipantBackfill.from_argv(["--aply"]) }
    end
  end

  private

  def run_script(*argv)
    out, _err = capture_io { ParticipantBackfill.from_argv(argv).run }
    out
  end

  def with_progress_every(value)
    original = ParticipantBackfill::PROGRESS_EVERY
    ParticipantBackfill.send(:remove_const, :PROGRESS_EVERY)
    ParticipantBackfill.const_set(:PROGRESS_EVERY, value)
    yield
  ensure
    ParticipantBackfill.send(:remove_const, :PROGRESS_EVERY)
    ParticipantBackfill.const_set(:PROGRESS_EVERY, original)
  end
end
