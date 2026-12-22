# frozen_string_literal: true

# Scans one newly attached photo for a field slip QR code and, when it
# finds one, has the model read the slip and attach the code it reads
# (see FieldSlip::QRDecoder and FieldSlip::ReadCodeAttacher). One job
# per photo (see ObservationImage), so a multi-photo upload costs one
# scan per image; once any photo attaches the slip, the rest no-op on
# the occurrence check.
#
# The photo of an import copy naming a slip already on an Occurrence
# joins that Occurrence: the copy is the iNat record of a specimen
# collected at the foray, and the slip in its photo says which one.
# Anyone else's photo of an in-use slip is left alone, since nobody
# is watching to confirm it.
#
# This restores the scan-first flow's automatic project filing for
# photo-first observations: DBG-style voucher slips (#5024) encode only
# the bare code, which a phone's camera app can't act on, so the first
# place MO ever sees the code may be the uploaded photo itself.
class DetectFieldSlipQRJob < ApplicationJob
  queue_as :default

  def perform(observation_id, image_id)
    observation = Observation.find_by(id: observation_id)
    image = Image.find_by(id: image_id)
    return unless observation && image && observation.occurrence_id.nil?
    return unless FieldSlip::QRDecoder.available?

    reading = FieldSlip::QRDecoder.reading(image)
    if reading.slip_codes.any?
      read_slip(observation, image, reading.slip_codes)
    elsif reading.qr_present
      # zbar decoded a QR but not a slip code (a DNA-sticker code, say):
      # the photo still holds a slip it could not read, so hand off to
      # the model-based read (see ResolveFieldSlipCodeJob).
      escalate(observation, image)
    end
  end

  private

  # zbar finds the slip photos and the model reads them: zbar's codes
  # pick the slip template, and the code the read returns is the one
  # attached (see FieldSlip::ReadCodeAttacher). A photo read before --
  # an import copy rescanned, say -- attaches from that read, with no
  # new model call and nothing a reviewer saw replaced. A read already
  # running is left to finish.
  def read_slip(observation, image, codes)
    extract = FieldSlipExtract.find_by(image_id: image.id)
    return if extract&.pending?

    if extract&.complete?
      FieldSlip::ReadCodeAttacher.attach(extract: extract,
                                         user: observation.user,
                                         observation: observation,
                                         qr_codes: codes)
    else
      ExtractFieldSlipJob.request(image: image, user: observation.user,
                                  observation: observation, qr_codes: codes)
    end
  end

  def escalate(observation, image)
    ResolveFieldSlipCodeJob.perform_later(observation.id, image.id,
                                          observation.user_id)
  end
end
