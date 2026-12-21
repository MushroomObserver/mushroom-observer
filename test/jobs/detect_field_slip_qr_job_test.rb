# frozen_string_literal: true

require("test_helper")

class DetectFieldSlipQRJobTest < ActiveJob::TestCase
  def setup
    @obs = observations(:minimal_unknown_obs)
    @obs.update!(occurrence: nil)
    @image = images(:in_situ_image)
    @obs.images << @image unless @obs.images.include?(@image)
  end

  def perform_with_code(code)
    perform_with_reading(slip_code: code, qr_present: code.present?)
  end

  def perform_with_reading(slip_code:, qr_present: false)
    reading = FieldSlip::QRDecoder::Reading.new(
      slip_code: slip_code, qr_present: qr_present
    )
    FieldSlip::QRDecoder.stub(:available?, true) do
      FieldSlip::QRDecoder.stub(:reading, reading) do
        DetectFieldSlipQRJob.perform_now(@obs.id, @image.id)
      end
    end
  end

  def test_attaches_the_decoded_slip_code
    perform_with_code("OPEN-0219")

    assert_equal("OPEN-0219", @obs.reload.field_slip.code)
    assert_includes(projects(:open_membership_project).observations.reload,
                    @obs)
  end

  # The image just proved itself to be a slip photo, so the read
  # starts right away -- by the time a reviewer arrives, the extract
  # is usually waiting.
  def test_a_fresh_attach_chains_the_extraction
    assert_enqueued_with(job: ExtractFieldSlipJob,
                         args: [@image.id, @obs.user.id]) do
      perform_with_code("OPEN-0219")
    end

    assert(FieldSlipExtract.find_by(image_id: @image.id).pending?)
  end

  # Adding photos to an already-linked observation never re-reads a
  # slip somebody may have reviewed.
  def test_no_extraction_chained_when_nothing_was_attached
    slip = FieldSlip.find_or_create_by_code("OPEN-0800", @obs.user)
    @obs.field_slip = slip
    @obs.save!

    assert_no_enqueued_jobs(only: ExtractFieldSlipJob) do
      perform_with_code("OPEN-0219")
    end
  end

  def test_an_import_copy_joins_the_occurrence_of_an_in_use_slip
    native = slip_holder("OPEN-0900")
    @obs.update!(reflected_at: Time.zone.now)

    assert_no_enqueued_jobs(only: ExtractFieldSlipJob) do
      perform_with_code("OPEN-0900")
    end

    assert_equal(native.reload.occurrence, @obs.reload.occurrence)
    assert_equal(native.id, @obs.occurrence.primary_observation_id)
  end

  # The slip stays in its Project; the copy's date is the violation.
  def test_an_import_copy_breaking_the_constraints_keeps_the_slip
    native = slip_holder("OPEN-0903")
    project = projects(:open_membership_project)
    project.update!(start_date: Date.new(2000, 1, 1),
                    end_date: Date.new(2100, 1, 1))
    @obs.update!(reflected_at: Time.zone.now, when: Date.new(1990, 1, 1))

    perform_with_code("OPEN-0903")

    assert_equal(project, native.reload.field_slip.project)
    assert_equal(native.occurrence, @obs.reload.occurrence)
    assert_includes(project.observations.reload, @obs)
    assert(project.violates_constraints?(@obs))
  end

  def test_anyone_else_leaves_an_in_use_slip_alone
    slip_holder("OPEN-0901")

    perform_with_code("OPEN-0901")

    assert_nil(@obs.reload.occurrence)
    item = FieldSlipReviewItem.find_by(observation: @obs)
    assert_equal(%w[scan OPEN-0901 in_use], [item.kind, item.code, item.reason])
    assert_equal(@image, item.image)
    assert_equal(FieldSlip.find_by(code: "OPEN-0901").project, item.project)
  end

  def test_leaves_the_observation_alone_when_the_photo_has_no_code
    perform_with_code(nil)

    assert_nil(@obs.reload.occurrence)
  end

  def test_noop_when_the_observation_is_already_linked
    slip = FieldSlip.find_or_create_by_code("OPEN-0800", @obs.user)
    @obs.field_slip = slip
    @obs.save!

    perform_with_code("OPEN-0219")

    assert_equal("OPEN-0800", @obs.reload.field_slip.code)
  end

  def test_noop_when_detection_is_unavailable
    FieldSlip::QRDecoder.stub(:available?, false) do
      DetectFieldSlipQRJob.perform_now(@obs.id, @image.id)
    end

    assert_nil(@obs.reload.occurrence)
  end

  def test_survives_vanished_records
    DetectFieldSlipQRJob.perform_now(-1, @image.id)
    DetectFieldSlipQRJob.perform_now(@obs.id, -1)

    assert_nil(@obs.reload.occurrence)
  end

  # zbar decoded a QR (a DNA-sticker code, say) but not a slip code:
  # the photo still holds a slip it could not read, so the model-based
  # read (ResolveFieldSlipCodeJob) takes over. The QR job itself
  # attaches nothing in this branch.
  def test_escalates_when_a_qr_is_present_but_not_a_slip_code
    assert_enqueued_with(job: ResolveFieldSlipCodeJob,
                         args: [@obs.id, @image.id, @obs.user_id]) do
      perform_with_reading(slip_code: nil, qr_present: true)
    end

    assert_nil(@obs.reload.occurrence)
  end

  def test_no_escalation_when_no_qr_was_decoded
    assert_no_enqueued_jobs(only: ResolveFieldSlipCodeJob) do
      perform_with_reading(slip_code: nil, qr_present: false)
    end
  end

  private

  def slip_holder(code)
    native = observations(:coprinus_comatus_obs)
    native.update!(occurrence: nil)
    native.field_slip = FieldSlip.find_or_create_by_code(code, native.user)
    native.save!
    native
  end
end
