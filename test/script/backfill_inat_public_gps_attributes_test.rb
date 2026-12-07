# frozen_string_literal: true

require("test_helper")
require(Rails.root.join("script/backfill_inat_public_gps_attributes").to_s)

class BackfillInatPublicGpsTest < UnitTestCase
  def setup
    @obs = observations(:minimal_unknown_obs)
  end

  def test_apply_fills_public_gps_from_snapshot
    make_reflection("Public lat/lng: 44.0179139,-123.1121278 +/-133 m")

    run_script("--apply")

    assert_equal({ lat: 44.0179139, lng: -123.1121278, margin_m: 133.0 },
                 @obs.reload.public_gps)
  end

  def test_apply_fills_observation_that_is_not_a_reflection
    @obs.update_columns(
      reflected_at: nil,
      notes: { Observation.inat_snapshot_key =>
                 "\nPublic lat/lng: 44.0179139,-123.1121278 +/-133 m\n" }
    )

    run_script("--apply")

    assert_in_delta(44.0179139, @obs.reload.inat_public_lat.to_f, 1e-7,
                    "Backfill should cover any Observation with a snapshot")
  end

  def test_notes_without_snapshot_are_left_nil
    @obs.update_columns(notes: { Other: "Found 2 m +/- 1 m from the trail" })

    out = run_script("--apply")

    assert_nil(@obs.reload.inat_public_lat)
    assert_not_includes(out, "observation #{@obs.id}",
                        "Notes without a snapshot should not be read")
  end

  def test_blank_margin_leaves_accuracy_nil
    make_reflection("Public lat/lng: 44.0179139,-123.1121278 +/- m")

    run_script("--apply")

    @obs.reload
    assert_in_delta(44.0179139, @obs.inat_public_lat.to_f, 1e-7)
    assert_nil(@obs.inat_public_accuracy)
  end

  def test_snapshot_without_public_gps_is_reported_and_left_nil
    make_reflection("Public lat/lng:  +/- m")

    out = run_script("--apply")

    assert_includes(out, "observation #{@obs.id}")
    assert_nil(@obs.reload.inat_public_lat)
  end

  def test_dry_run_writes_nothing
    make_reflection("Public lat/lng: 44.0179139,-123.1121278 +/-133 m")

    out = run_script

    assert_nil(@obs.reload.inat_public_lat)
    assert_includes(out, "Dry run - nothing written.")
  end

  def test_unknown_argument_aborts
    assert_raises(SystemExit) do
      capture_io { InatPublicGpsBackfill.new(["--aply"]) }
    end
  end

  def test_progress_goes_to_stderr
    make_reflection("Public lat/lng: 44.0179139,-123.1121278 +/-133 m")
    stub_const_progress(1) do
      _out, err = capture_io { InatPublicGpsBackfill.new([]).run }
      assert_match(%r{\d+/\d+}, err)
    end
  end

  private

  def make_reflection(public_line)
    @obs.update_columns(
      reflected_at: Time.zone.now,
      notes: { Observation.inat_snapshot_key => "\n#{public_line}\n" }
    )
  end

  def run_script(*argv)
    out, _err = capture_io { InatPublicGpsBackfill.new(argv).run }
    out
  end

  def stub_const_progress(value)
    original = InatPublicGpsBackfill::PROGRESS_EVERY
    InatPublicGpsBackfill.send(:remove_const, :PROGRESS_EVERY)
    InatPublicGpsBackfill.const_set(:PROGRESS_EVERY, value)
    yield
  ensure
    InatPublicGpsBackfill.send(:remove_const, :PROGRESS_EVERY)
    InatPublicGpsBackfill.const_set(:PROGRESS_EVERY, original)
  end
end
