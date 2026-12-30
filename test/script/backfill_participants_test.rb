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
