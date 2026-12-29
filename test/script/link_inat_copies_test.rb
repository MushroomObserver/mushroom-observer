# frozen_string_literal: true

require("test_helper")
require(Rails.root.join("script/link_inat_copies").to_s)

class LinkInatCopiesTest < UnitTestCase
  include ActiveJob::TestHelper

  FakeImport = Struct.new(:matching) do
    def check = matching
    def matching_for(_native) = matching
    def rejections_for(_native) = { "388000002" => :not_a_fungus }
    def run = InatImport.new(id: 77)
  end

  def setup
    super
    @project = projects(:open_membership_project)
    @native = observations(:coprinus_comatus_obs)
    @native.update_column(:occurrence_id, nil)
    @native.update!(field_slip: FieldSlip.find_or_create_by_code(
      "OPEN-0980", @native.user
    ))
    @native.update!(notes: { Other: "iNat 387314240, iNat 388000001, " \
                                    "iNat 3873452" })
    @project.add_observation(@native)
    @copy = observations(:minimal_unknown_obs)
    @copy.update_column(:occurrence_id, nil)
    @copy.update!(reflected_at: Time.zone.now)
    @copy.images << images(:in_situ_image)
    @project.add_observation(@copy)
    ExternalLink.create!(user: @copy.user, target: @copy,
                         external_site: external_sites(:inaturalist),
                         external_id: "387314240", relationship: :import)
  end

  def run_script(*argv)
    out, _err = capture_io do
      script = LinkInatCopies.parse([@project.id.to_s, *argv])
      script.stub(:sleep, nil) { script.run }
    end
    out
  end

  def test_dry_run_lists_what_it_would_do_and_writes_nothing
    out = nil
    assert_no_enqueued_jobs(only: DetectFieldSlipQRJob) do
      Inat::CitedImport.stub(:new, FakeImport.new(["388000001"])) do
        out = run_script("--rescan", "--import")
      end
    end

    assert_match(/observation #{@native.id} cites 387314240 copy #{@copy.id}/,
                 out)
    assert_match(/implausible:\n  observation #{@native.id} cites 3873452/,
                 out)
    assert_match(/Would queue \d+ photo scans for 1 import copies/, out)
    assert_match(/cites 388000001: would import 388000001/, out)
    assert_match(/388000001; turned away 388000002 \(not a fungus\)/, out)
    assert_match(/Would import 1 records in one import/, out)
    assert_match(/Dry run.*--rescan --import --apply/, out)
    assert_nil(@copy.reload.occurrence_id)
  end

  def test_apply_links_and_queues_the_scans
    other = observations(:detailed_unknown_obs)
    other.update_column(:occurrence_id, nil)
    other.update!(reflected_at: Time.zone.now)
    other.images << images(:turned_over_image)
    @project.add_observation(other)

    assert_enqueued_with(job: DetectFieldSlipQRJob,
                         args: [other.id, images(:turned_over_image).id]) do
      Inat::CitedImport.stub(:new, FakeImport.new(["388000001"])) do
        @out = run_script("--rescan", "--import", "--apply")
      end
    end

    assert_match(/cites 388000001: imported 388000001/, @out)
    assert_match(/Import 77 brings in 1 records/, @out)

    assert_equal(@native.reload.occurrence, @copy.reload.occurrence)
  end

  def test_logged_in_use_refusals_join_import_copies
    other = observations(:detailed_unknown_obs)
    other.update_column(:occurrence_id, nil)
    other.update!(reflected_at: Time.zone.now)
    @project.add_observation(other)
    line = "I, [2026-12-18T22:01:02] INFO -- : DetectFieldSlipQRJob: " \
           "OPEN-0980 -> in_use (observation #{other.id}, image 9)\n"
    Tempfile.create(["production", ".log.gz"]) do |file|
      Zlib::GzipWriter.open(file.path) { |gz| gz.write(line) }

      assert_match(/observation #{other.id} OPEN-0980: would_join/,
                   run_script(file.path))
      assert_nil(other.reload.occurrence_id)

      assert_match(/observation #{other.id} OPEN-0980: joined/,
                   run_script(file.path, "--apply"))
      assert_equal(@native.reload.occurrence, other.reload.occurrence)
    end
  end

  # A plain log is read too. A copy the slip's Occurrence already holds
  # is settled and not listed; one in another Occurrence is listed.
  def test_plain_log_lists_copies_in_another_occurrence
    elsewhere = observations(:detailed_unknown_obs)
    elsewhere.update_column(:occurrence_id, nil)
    elsewhere.update!(reflected_at: Time.zone.now,
                      field_slip: FieldSlip.find_or_create_by_code(
                        "OPEN-0981", elsewhere.user
                      ))
    @project.add_observation(elsewhere)
    @copy.update_column(:occurrence_id, @native.reload.occurrence_id)
    Tempfile.create(["production", ".log"]) do |file|
      File.write(file.path, [@copy, elsewhere].map do |obs|
        "DetectFieldSlipQRJob: OPEN-0980 -> in_use " \
        "(observation #{obs.id}, image 9)\n"
      end.join)

      out = run_script(file.path)

      assert_match(/observation #{elsewhere.id} OPEN-0980: already_in_an/,
                   out)
      assert_no_match(/observation #{@copy.id} OPEN-0980/, out)
      assert_equal(0, FieldSlipReviewItem.count)

      run_script(file.path, "--apply")
      item = FieldSlipReviewItem.find_by(observation: elsewhere)
      assert_equal(%w[scan OPEN-0980 already_in_an_occurrence],
                   [item.kind, item.code, item.reason])
      assert_not(FieldSlipReviewItem.exists?(observation: @copy))
    end
  end

  def test_a_copy_refused_two_slips_reports_both
    other = observations(:detailed_unknown_obs)
    other.update_column(:occurrence_id, nil)
    other.update!(reflected_at: Time.zone.now)
    @project.add_observation(other)
    Tempfile.create(["production", ".log"]) do |file|
      File.write(file.path, %w[OPEN-0980 OPEN-0980 OPEN-0982].map do |code|
        "DetectFieldSlipQRJob: #{code} -> in_use " \
        "(observation #{other.id}, image 9)\n"
      end.join)

      out = run_script(file.path)

      assert_match(/refusals in the logs for this Project: 2/, out)
      assert_match(/observation #{other.id} OPEN-0980: would_join/, out)
      assert_match(/observation #{other.id} OPEN-0982: slip_has_no/, out)
    end
  end

  def test_progress_reports_every_hundred_observations
    script = LinkInatCopies.parse([@project.id.to_s])
    _out, err = capture_io { script.send(:progress, 100, "citations") }

    assert_match(/citations: 100 observations/, err)
  end

  def test_unknown_arguments_abort
    assert_raises(SystemExit) do
      capture_io { LinkInatCopies.parse([@project.id.to_s, "--aply"]) }
    end
    assert_raises(SystemExit) { capture_io { LinkInatCopies.parse([]) } }
  end
end
