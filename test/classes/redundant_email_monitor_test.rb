# frozen_string_literal: true

require("test_helper")

class RedundantEmailMonitorTest < UnitTestCase
  include ActiveJob::TestHelper

  def test_alerts_once_when_one_email_repeats
    with_memory_cache do
      assert_no_enqueued_jobs(only: RedundantEmailAlertJob) do
        (RedundantEmailMonitor::THRESHOLD - 1).times { record(rolf) }
      end
      assert_enqueued_jobs(1, only: RedundantEmailAlertJob) do
        record(rolf)
      end
      assert_no_enqueued_jobs(only: RedundantEmailAlertJob) do
        record(rolf)
      end
    end
  end

  def test_counts_each_subject_separately
    with_memory_cache do
      assert_no_enqueued_jobs(only: RedundantEmailAlertJob) do
        (RedundantEmailMonitor::THRESHOLD - 1).times { record(rolf) }
        (RedundantEmailMonitor::THRESHOLD - 1).times do
          record(rolf, subject: "A different subject")
        end
      end
    end
  end

  def test_counts_each_recipient_separately
    with_memory_cache do
      assert_no_enqueued_jobs(only: RedundantEmailAlertJob) do
        (RedundantEmailMonitor::THRESHOLD - 1).times { record(rolf) }
        (RedundantEmailMonitor::THRESHOLD - 1).times { record(mary) }
      end
    end
  end

  # An address is all there is to name a recipient that is not a User.
  def test_alerts_for_an_address_recipient
    with_memory_cache do
      assert_enqueued_jobs(1, only: RedundantEmailAlertJob) do
        RedundantEmailMonitor::THRESHOLD.times do
          record(MO.webmaster_email_address)
        end
      end
    end
  end

  # The test environment caches nothing, so increment answers nil.
  def test_stays_quiet_when_the_cache_keeps_nothing
    assert_no_enqueued_jobs(only: RedundantEmailAlertJob) do
      (RedundantEmailMonitor::THRESHOLD + 1).times { record(rolf) }
    end
  end

  private

  def record(recipient, subject: "A repeated subject")
    RedundantEmailMonitor.record(mailer: "InatImportDigestMailer",
                                 recipient: recipient, subject: subject)
  end

  def with_memory_cache(&block)
    Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new, &block)
  end
end
