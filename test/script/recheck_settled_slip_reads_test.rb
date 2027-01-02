# frozen_string_literal: true

require("test_helper")
require(Rails.root.join("script/recheck_settled_slip_reads").to_s)

class RecheckSettledSlipReadsTest < UnitTestCase
  def setup
    super
    @project = projects(:eol_project)
    @unlinked = settled_read(observations(:minimal_unknown_obs),
                             { "Other Codes" => "iNat 386448182" })
    detailed = observations(:detailed_unknown_obs)
    @agreeing = settled_read(detailed, { "Date" => detailed.when.to_s })
  end

  def settled_read(obs, fields, reviewer: nil)
    @project.add_observation(obs)
    image = Image.create!(user: rolf, when: Time.zone.today)
    obs.images << image
    result = FieldSlip::Extractor::Result.new(
      provider: "gemini", model: "m", template: "mo", raw: {},
      fields: fields, confidence: fields.transform_values { "high" }
    )
    extract = FieldSlipExtract.record(image:, user: rolf,
                                      prompt_version: "1", result:)
    extract.update!(reviewed_at: Time.zone.now, reviewed_by: reviewer)
    extract
  end

  def run_script(*argv)
    out, _err = capture_io do
      RecheckSettledSlipReads.parse([@project.id.to_s, *argv]).run
    end
    out
  end

  def test_dry_run_lists_reads_and_writes_nothing
    out = run_script

    assert_match(/image #{@unlinked.image_id} .*inat_not_linked/, out)
    assert_no_match(/image #{@agreeing.image_id} /, out)
    assert_match(/Dry run - nothing written\. To return 1 reads/, out)
    assert_predicate(@unlinked.reload, :reviewed?)
  end

  def test_apply_returns_reads_to_the_list
    out = run_script("--apply")

    assert_match(/Returned 1 reads/, out)
    assert_not(@unlinked.reload.reviewed?)
    assert_predicate(@agreeing.reload, :reviewed?)
  end

  def test_a_saved_read_returns_only_when_its_number_was_kept
    obs = observations(:coprinus_comatus_obs)
    kept = settled_read(obs, { "Other Codes" => "iNat 386448182" },
                        reviewer: rolf)
    obs.update!(notes: { Other_Codes: "386448182" })
    left = settled_read(observations(:agaricus_campestris_obs),
                        { "Other Codes" => "iNat 386448183" },
                        reviewer: rolf)

    out = run_script

    assert_match(/image #{kept.image_id} .*saved iNat number 386448182/, out)
    assert_no_match(/image #{left.image_id} /, out)
  end

  def test_an_unusable_value_is_named
    unusable = settled_read(observations(:coprinus_comatus_obs),
                            { "Date" => "July 30" })

    assert_match(/image #{unusable.image_id} .*Date unusable/, run_script)
  end

  def test_long_runs_report_progress
    script = RecheckSettledSlipReads.new(@project)
    _out, err = capture_io do
      script.send(:progress, 0)
      script.send(:progress, RecheckSettledSlipReads::PROGRESS_EVERY)
    end

    assert_match(
      /\A  #{RecheckSettledSlipReads::PROGRESS_EVERY} reads checked/o, err
    )
  end

  def test_unknown_arguments_abort
    assert_raises(SystemExit) do
      capture_io { RecheckSettledSlipReads.parse([@project.id.to_s, "--aply"]) }
    end
  end
end
