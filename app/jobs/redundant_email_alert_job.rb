# frozen_string_literal: true

# Carries a RedundantEmailMonitor hit to the #alerts channel. A job
# rather than a direct notify, so the alert is logged and de-duplicated
# the way every other job alert is, and so the mailer that tripped it
# does not wait on the notification.
class RedundantEmailAlertJob < ApplicationJob
  queue_as(:maintenance)

  def perform(mailer:, recipient:, subject:, count:, window_hours:)
    alert("#{mailer} has sent #{recipient} #{count} emails with the " \
          "subject #{subject.inspect} within #{window_hours} hours. " \
          "Something is re-sending the same email; see issue #5861 for " \
          "the import digest that prompted this check.")
  end
end
