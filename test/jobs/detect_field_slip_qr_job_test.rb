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

  def perform_with_reading(slip_code:, qr_present: false,
                           slip_codes: [slip_code].compact)
    reading = FieldSlip::QRDecoder::Reading.new(
      slip_code: slip_code, qr_present: qr_present, slip_codes: slip_codes
    )
    FieldSlip::QRDecoder.stub(:available?, true) do
      FieldSlip::QRDecoder.stub(:reading, reading) do
        DetectFieldSlipQRJob.perform_now(@obs.id, @image.id)
      end
    end
  end

  # zbar finds the slip photo; the model reads it, with the QR codes
  # along to pick the template and to stand in for a read with no code.
  def test_a_slip_code_starts_a_read_for_this_observation
    assert_enqueued_with(
      job: ExtractFieldSlipJob,
      args: [@image.id, @obs.user.id, @obs.id, ["OPEN-0219"]]
    ) do
      perform_with_code("OPEN-0219")
    end

    assert(FieldSlipExtract.find_by(image_id: @image.id).pending?)
    assert_nil(@obs.reload.occurrence, "the read attaches, not the scan")
  end

  def test_two_slip_codes_start_one_read_carrying_both
    codes = %w[OPEN-0219 OPEN-0007]
    assert_enqueued_with(job: ExtractFieldSlipJob,
                         args: [@image.id, @obs.user.id, @obs.id, codes]) do
      perform_with_reading(slip_code: nil, qr_present: true,
                           slip_codes: codes)
    end
    assert_no_enqueued_jobs(only: ResolveFieldSlipCodeJob)
  end

  # A photo read before attaches from that read, and is not read again.
  def test_a_photo_read_before_attaches_without_a_new_read
    FieldSlipExtract.record(
      image: @image, user: @obs.user, prompt_version: "1",
      result: FieldSlip::Extractor::Result.new(
        provider: "g", model: "m", raw: {}, confidence: {}, template: "mo",
        fields: { "Field Slip Code" => "OPEN-0219" }
      )
    )

    assert_no_enqueued_jobs(only: ExtractFieldSlipJob) do
      perform_with_code("OPEN-0007")
    end

    assert_equal("OPEN-0219", @obs.reload.field_slip.code)
  end

  # A second scan of the photo (one per Observation sharing it) leaves
  # the read already running to finish.
  def test_a_running_read_is_not_started_again
    FieldSlipExtract.start!(image: @image, user: @obs.user)

    assert_no_enqueued_jobs(only: ExtractFieldSlipJob) do
      perform_with_code("OPEN-0219")
    end
  end

  def test_leaves_the_observation_alone_when_the_photo_has_no_code
    assert_no_enqueued_jobs(only: ExtractFieldSlipJob) do
      perform_with_code(nil)
    end

    assert_nil(@obs.reload.occurrence)
  end

  # Adding photos to an already-linked observation does not re-read a
  # slip somebody may have reviewed.
  def test_noop_when_the_observation_is_already_linked
    slip = FieldSlip.find_or_create_by_code("OPEN-0800", @obs.user)
    @obs.field_slip = slip
    @obs.save!

    assert_no_enqueued_jobs(only: ExtractFieldSlipJob) do
      perform_with_code("OPEN-0219")
    end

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
end
