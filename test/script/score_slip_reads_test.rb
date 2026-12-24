# frozen_string_literal: true

require("test_helper")
require("csv")
require(Rails.root.join("script/score_slip_reads").to_s)

class ScoreSlipReadsTest < UnitTestCase
  def setup
    super
    @project = projects(:eol_project)
    @matching = read_on(observations(:minimal_unknown_obs),
                        Image.create!(user: rolf, when: Time.zone.today),
                        "Date" => "2006-05-11")
    @differing = read_on(observations(:detailed_unknown_obs),
                         images(:turned_over_image), "Date" => "1999-01-01")
    @csv = Rails.root.join("tmp/score_slip_reads_test_#{Process.pid}.csv").
           to_s
  end

  def teardown
    FileUtils.rm_f(@csv)
    super
  end

  def read_on(obs, image, fields)
    @project.add_observation(obs)
    obs.images << image unless obs.images.include?(image)
    result = FieldSlip::Extractor::Result.new(
      provider: "gemini", model: "m", template: "mo", raw: {},
      fields: fields, confidence: fields.transform_values { "high" }
    )
    FieldSlipExtract.record(image: image, user: rolf, prompt_version: "1",
                            result: result)
  end

  def run_script(*argv)
    out, _err = capture_io do
      ScoreSlipReads.parse([@project.id.to_s, "--csv", @csv, *argv]).run
    end
    out
  end

  def test_dry_run_ranks_reads_and_marks_nothing
    out = run_script

    rows = CSV.read(@csv, headers: true)
    assert_equal(@differing.id.to_s, rows.first["extract_id"],
                 "the riskiest read comes first")
    assert_includes(rows.pluck("extract_id"), @matching.id.to_s)
    assert_match(/Dry run - nothing written/, out)
    assert_not(@matching.reload.reviewed?)
  end

  def test_apply_settles_only_matching_reads
    out = run_script("--apply")

    assert_match(/Settled 1 reads/, out)
    assert(@matching.reload.reviewed?)
    assert_nil(@matching.reviewed_by)
    assert_not(@differing.reload.reviewed?)
  end

  def test_reviewed_reads_are_left_out
    @matching.mark_reviewed!(rolf)
    run_script

    ids = CSV.read(@csv, headers: true).pluck("extract_id")
    assert_not_includes(ids, @matching.id.to_s)
  end

  def test_long_runs_report_progress
    script = ScoreSlipReads.new(@project, csv: @csv)
    _out, err = capture_io do
      script.send(:progress, 0)
      script.send(:progress, ScoreSlipReads::PROGRESS_EVERY)
    end

    assert_match(/\A  #{ScoreSlipReads::PROGRESS_EVERY} reads scored/o, err)
  end

  def test_an_unknown_argument_aborts
    assert_raises(SystemExit) do
      capture_io { ScoreSlipReads.parse([@project.id.to_s, "--aply"]) }
    end
  end

  def test_csv_without_a_path_aborts
    [["--csv"], ["--csv", "--apply"]].each do |tail|
      assert_raises(SystemExit, tail.inspect) do
        capture_io { ScoreSlipReads.parse([@project.id.to_s, *tail]) }
      end
    end
  end
end
