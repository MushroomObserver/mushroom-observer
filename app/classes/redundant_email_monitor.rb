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
  # ten-minute loop trips this within the hour. A month of production
  # mail logs replayed through script/replay_email_tripwire.rb holds
  # nothing else that reaches six: a burst from one person's activity
  # is many records, not one repeated, so it lands on a counter each.
  THRESHOLD = 6
  # How many records an alert names before it summarizes the rest.
  RECORDS_SHOWN = 10
  # view_params nests a record one or two levels down at most (an array
  # of namings, a hash of merge participants).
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

  # Two emails about the same records are the same email however their
  # subject lines read, which is what a digest rebuilding one list every
  # cycle sends; two about different records are not, however alike the
  # subjects look. The subject is the fallback for a mailer whose view
  # params name no record (a password reset, a verification).
  def fingerprint
    @records.presence&.join(",") || @subject
  end

  # "Class#id" per record the email is about, less the recipient, who is
  # in the key already.
  def record_keys(about)
    walk(about).flat_map { |value| keys_for(value) }.uniq.sort
  end

  def keys_for(value)
    return [] unless value.is_a?(ActiveRecord::Base)
    return [] if value == @recipient

    keys = ["#{value.class}##{value.id}"]
    keys << "Observation##{value.observation_id}" if observation_owned?(value)
    keys
  end

  # A naming or a sequence is recognized by the observation it sits on,
  # which is the id someone reading the alert can open. The record's id
  # goes in the fingerprint too, so two namings on one observation stay
  # distinct.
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

  # An address is crc32'd for the same reason the fingerprint is: it is
  # the one thing identifying a recipient that is not a User, and the
  # key is the part that gets stored.
  def recipient_key
    return "user-#{@recipient.id}" if user?

    "address-#{Zlib.crc32(@recipient.to_s)}"
  end

  # A User is named by id and login; an address is all there is to say
  # about a recipient that is not one (a webmaster or admin address).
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
