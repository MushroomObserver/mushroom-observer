# frozen_string_literal: true

class FieldSlip
  # Attaches the slip a read names to the Observation its photo belongs
  # to. A background act, so Attacher's guards keep it safe: not an
  # Observation that has a slip, not somebody else's slip -- except
  # that an import copy joins the Occurrence of an in-use slip (see
  # DetectFieldSlipQRJob). When a photo scan asked for the read, it
  # names the Observation, and a single QR code stands in for a read
  # that found no code; two QR codes are two slips, so neither does.
  class ReadCodeAttacher
    def self.attach(...) = new(...).attach

    def initialize(extract:, user:, observation: nil, qr_codes: [])
      @extract = extract
      @user = user
      @observation = observation
      @qr_codes = qr_codes
    end

    # The Attacher result, or nil when there was nothing to attach.
    def attach
      target = target_observation
      code = read_code
      return unless target && code

      result = FieldSlip::Attacher.attach(
        observation: target, code: code, user: @user,
        join_in_use: target.reflection?
      )
      Rails.logger.info(
        "FieldSlip::ReadCodeAttacher: #{code} -> #{result} " \
        "(observation #{target.id}, image #{@extract.image_id})"
      )
      FieldSlipReviewItem.record_scan!(observation: target,
                                       image: @extract.image,
                                       code: code, result: result)
      result
    end

    private

    def read_code
      code = @extract.value_for(@extract.template.code_field).to_s.strip
      code.presence || (@qr_codes.first if @qr_codes.one?)
    end

    def target_observation
      return sole_slipless_observation unless @observation

      @observation if @observation.occurrence_id.nil?
    end

    # An image on several Observations makes "whose slip is this?"
    # ambiguous, and a background guess would take the slip from the
    # right one. Only the review's human decides those.
    def sole_slipless_observation
      observations = @extract.image.observations.to_a
      return unless observations.one?

      observation = observations.first
      observation if observation.occurrence_id.nil?
    end
  end
end
