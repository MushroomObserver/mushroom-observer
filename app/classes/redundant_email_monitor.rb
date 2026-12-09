# frozen_string_literal: true

require("zlib")

# Tripwire for a mailer sending one person the same email over and over.
# Every `mo_mail` records a tick against the mailer, the recipient and
# the subject; when one fingerprint's ticks reach THRESHOLD inside
# WINDOW, an alert goes to the #alerts channel and that fingerprint
# stays quiet for the rest of the window.
#
# Alert-only. A flood is a bug somewhere else -- a digest rebuilding the
# same list every cycle, a job re-running a notification -- and which
# bug it is decides the fix, so nothing is suppressed here.
class RedundantEmailMonitor
  WINDOW = 3.hours
  # Ten minutes is the shortest cycle MO runs a mailer from, so a
  # ten-minute loop trips this inside two hours, while a burst from one
  # person's activity (a foray's worth of uploads, a thread of comments)
  # stays under it.
  THRESHOLD = 12

  def self.record(...) = new(...).record

  def initialize(mailer:, recipient:, subject:)
    @mailer = mailer.to_s
    @recipient = recipient
    @subject = subject.to_s
  end

  def record
    return unless tick == THRESHOLD

    RedundantEmailAlertJob.perform_later(
      mailer: @mailer, recipient: recipient_label, subject: @subject,
      count: THRESHOLD, window_hours: WINDOW.in_hours.to_i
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

  # crc32 of the subject rather than the subject itself: a subject
  # carries a name, a place or a person into the key otherwise.
  def cache_key
    "redundant-email/#{@mailer}/#{recipient_key}/#{Zlib.crc32(@subject)}"
  end

  def recipient_key
    user? ? "user-#{@recipient.id}" : @recipient.to_s
  end

  # A User is named by id and login; an address is all there is to say
  # about a recipient that is not one (a webmaster or admin address).
  def recipient_label
    return @recipient.to_s unless user?

    "user #{@recipient.id} (#{@recipient.login})"
  end

  def user? = @recipient.is_a?(::User)
end
