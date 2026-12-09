# frozen_string_literal: true

require("test_helper")

class RedundantEmailAlertJobTest < ActiveJob::TestCase
  def test_alert_names_the_mailer_recipient_and_subject
    job = RedundantEmailAlertJob.new
    message = nil

    job.stub(:alert, ->(text) { message = text }) do
      job.perform(mailer: "InatImportDigestMailer",
                  recipient: "user 213797 (importer)",
                  subject: "2 new iNaturalist observations",
                  count: 12, window_hours: 3)
    end

    assert_includes(message, "InatImportDigestMailer")
    assert_includes(message, "user 213797 (importer)")
    assert_includes(message, "2 new iNaturalist observations")
    assert_includes(message, "12")
    assert_includes(message, "3 hours")
  end
end
