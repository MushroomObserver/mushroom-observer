# frozen_string_literal: true

require("zlib")

# Tripwire for a mailer sending one person the same email over and over.
# Every `mo_mail` records a tick against the mailer, the recipient and
# what the email is about; when one fingerprint's ticks reach THRESHOLD
# inside WINDOW, an alert goes to the #alerts channel and that
# fingerprint stays quiet for the rest of the window.
#
# Alert-only. A flood is a bug somewhere else -- a digest rebuilding the
# same list every cycle, a job re-running a notification -- and which
# bug it is decides the fix, so nothing is suppressed here.
class RedundantEmailMonitor
  WINDOW = 1.hour
  # Ten minutes is the shortest cycle MO runs a mailer from, so a
  # ten-minute loop trips this within the hour. Nothing in a month of
  # production mail logs reaches six: a burst of ordinary activity is
  # email about many different records, and each set of records counts
  # separately.
  THRESHOLD = 6
  # How many records an alert names before it summarizes the rest.
  RECORDS_SHOWN = 10
  # A record sits one or two levels down in view_params (an array of
  # namings, a hash of merge participants); the rest is headroom.
  MAX_DEPTH = 4

  def self.record(...) = new(...).record

  # about: the view params the mailer hands its view, which is where the
  # records an email concerns already are -- no mailer has to opt in.
  def initialize(mailer:, recipient:, subject:, about: nil)
    @mailer = mailer.to_s
    @recipient = recipient
    @subject = subject.to_s
    @records = record_keys(about)
  end

  def record
    return unless tick == THRESHOLD

    RedundantEmailAlertJob.perform_later(
      mailer: @mailer, recipient: recipient_label, about: about_label,
      count: THRESHOLD, window: WINDOW.inspect
    )
  end

  private

  # Rails.cache is Solid Cache in production, where increment is a
  # locked read-modify-write and the expiry is set when the entry is
  # created -- so the count covers a window opening at the first tick.
  # A store that keeps nothing (the test environment's :null_store)
  # answers nil, and the tripwire stays quiet.
  def tick
    Rails.cache.increment(cache_key, 1, expires_in: WINDOW)
  end

  # crc32 of the fingerprint rather than the fingerprint itself: a
  # subject carries a name, a place or a person into the key otherwise.
  def cache_key
    "redundant-email/#{@mailer}/#{recipient_key}/#{Zlib.crc32(fingerprint)}"
  end

  # Records, not the subject: a digest rebuilding one list sends a
  # subject that reads differently each cycle (it carries a count),
  # and two emails about different records can read alike. The subject
  # is the fallback for a mailer whose view params name no record (a
  # password reset, a verification).
  def fingerprint
    @records.presence&.join(",") || @subject
  end

  # "Class#id" per record the email is about.
  def record_keys(about)
    walk(about).flat_map { |value| keys_for(value) }.uniq.sort
  end

  def keys_for(value)
    return [] unless value.is_a?(ActiveRecord::Base)
    # The recipient is in the cache key already.
    return [] if value == @recipient

    keys = ["#{value.class}##{value.id}"]
    # A naming or a sequence is recognized by the observation it sits
    # on, which is the id someone reading the alert can open. The
    # record's id stays in the fingerprint, so two namings on one
    # observation remain distinct.
    keys << "Observation##{value.observation_id}" if observation_owned?(value)
    keys
  end

  def observation_owned?(value)
    value.respond_to?(:observation_id) && value.observation_id.present?
  end

  def walk(value, depth = 0)
    return [] if depth >= MAX_DEPTH

    case value
    when Hash then value.values.flat_map { |v| walk(v, depth + 1) }
    when Array then value.flat_map { |v| walk(v, depth + 1) }
    else [value]
    end
  end

  # An address is crc32'd too, for the reason cache_key gives.
  def recipient_key
    return "user-#{@recipient.id}" if user?

    "address-#{Zlib.crc32(@recipient.to_s)}"
  end

  # The alert text, unlike the key, names a recipient plainly -- and an
  # address is all there is to name one that is not a User.
  def recipient_label
    return @recipient.to_s unless user?

    "user #{@recipient.id} (#{@recipient.login})"
  end

  # What the repeats have in common, which is what someone reading the
  # alert needs in order to tell a loop from ordinary activity.
  def about_label
    return @subject.inspect if @records.empty?
    return @records.join(", ") if @records.size <= RECORDS_SHOWN

    "#{@records.first(RECORDS_SHOWN).join(", ")} and " \
      "#{@records.size - RECORDS_SHOWN} more"
  end

  def user? = @recipient.is_a?(::User)
end
