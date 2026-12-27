# frozen_string_literal: true

# Machine-reads one field slip photo in the background (see
# FieldSlip::Extractor), so the ~15-second provider call runs while the
# collector is still photographing instead of behind a spinner. The
# review page shows the extract's status: pending while this runs,
# failed (with the error and a retry button) if the provider chokes,
# the review form once `record` lands.
class ExtractFieldSlipJob < ApplicationJob
  queue_as :default

  # A timeout is the provider being busy -- most often a batch of reads
  # queued at once -- and a later try usually reads the slip, so it is
  # tried again before the read is marked failed.
  TIMEOUT_ATTEMPTS = 3
  TIMEOUT_WAIT = 2.minutes

  # The one entry point: writes the pending row first, so the review
  # page has a status to show from the moment the job is queued. A
  # photo scan passes its Observation and the QR codes it decoded (see
  # FieldSlip::ReadCodeAttacher).
  def self.request(image:, user:, observation: nil, qr_codes: [])
    FieldSlipExtract.start!(image: image, user: user)
    args = [image.id, user.id]
    args += [observation.id, qr_codes] if observation
    perform_later(*args)
  end

  def perform(image_id, user_id, observation_id = nil, qr_codes = [])
    image = Image.find_by(id: image_id)
    user = User.find_by(id: user_id)
    return unless image && user

    observation = observation_id && Observation.find_by(id: observation_id)
    # If the Observation a scan asked for was deleted while this waited,
    # the read is still recorded, but its code is attached nowhere.
    attach = observation_id.nil? || observation.present?
    extract(image, user, observation, qr_codes, attach)
  end

  private

  def extract(image, user, observation, qr_codes, attach)
    context = FieldSlip::Extractor::Context.for_image(
      image, observation: observation, code: qr_codes.first
    )
    result = FieldSlip::Extractor.default.extract(image, context: context)
    extract = FieldSlipExtract.record(
      image: image, user: user, result: result,
      prompt_version: FieldSlip::Extractor::PROMPT_VERSION
    )
    if attach
      FieldSlip::ReadCodeAttacher.attach(extract: extract, user: user,
                                         observation: observation,
                                         qr_codes: qr_codes)
    end
    settle_if_safe(extract)
    extract
  rescue RestClient::Exceptions::Timeout => e
    return retry_job(wait: TIMEOUT_WAIT) if executions < TIMEOUT_ATTEMPTS

    record_failure(image, user, e)
  rescue StandardError => e
    record_failure(image, user, e)
  end

  def record_failure(image, user, error)
    # Not re-raised -- the failed extract row IS the retry mechanism
    # (the review page's Try Again button) -- so the details have to be
    # logged here or they exist nowhere.
    Rails.logger.error(
      "ExtractFieldSlipJob failed on image #{image.id}: " \
      "#{error.class}: #{error.message}\n" \
      "#{error.backtrace&.first(10)&.join("\n")}"
    )
    FieldSlipExtract.fail!(image: image, user: user, error: error.message)
  end

  # A read that would change nothing on its Observation, or only add
  # what is safe to add without a person (see ReadScore#settle!), is
  # settled here and stays off the Slip Review list.
  def settle_if_safe(extract)
    FieldSlip::ReadScore.new(extract.reload).settle!
  end
end
