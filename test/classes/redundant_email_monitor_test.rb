# frozen_string_literal: true

require("test_helper")

class RedundantEmailMonitorTest < UnitTestCase
  include ActiveJob::TestHelper

  def setup
    super
    @naming = namings(:coprinus_comatus_other_naming)
    @other_naming = namings(:coprinus_comatus_naming)
  end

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

  # A digest's subject carries a count, so rebuilding the same list
  # reads as a different email whenever the list changes size. The
  # records it is about stay the same, and those are what count.
  def test_counts_by_records_not_subject
    with_memory_cache do
      assert_enqueued_jobs(1, only: RedundantEmailAlertJob) do
        RedundantEmailMonitor::THRESHOLD.times do |i|
          record(rolf, subject: "#{i} new observations")
        end
      end
    end
  end

  def test_counts_each_set_of_records_separately
    with_memory_cache do
      assert_no_enqueued_jobs(only: RedundantEmailAlertJob) do
        (RedundantEmailMonitor::THRESHOLD - 1).times { record(rolf) }
        (RedundantEmailMonitor::THRESHOLD - 1).times do
          record(rolf, namings: [@other_naming])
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

  # A mailer whose view params name no record (a password reset, a
  # verification) falls back to the subject line.
  def test_counts_by_subject_when_no_records_are_named
    with_memory_cache do
      assert_no_enqueued_jobs(only: RedundantEmailAlertJob) do
        RedundantEmailMonitor::THRESHOLD.times do |i|
          RedundantEmailMonitor.record(mailer: "PasswordMailer",
                                       recipient: rolf,
                                       subject: "New Password #{i}",
                                       about: { receiver: rolf })
        end
      end
      assert_enqueued_jobs(1, only: RedundantEmailAlertJob) do
        RedundantEmailMonitor::THRESHOLD.times do
          RedundantEmailMonitor.record(mailer: "PasswordMailer",
                                       recipient: rolf,
                                       subject: "New Password",
                                       about: { receiver: rolf })
        end
      end
    end
  end

  def test_alert_names_the_records_the_repeats_share
    with_memory_cache do
      RedundantEmailMonitor::THRESHOLD.times { record(rolf) }
    end
    job = enqueued_jobs.find { |j| j["job_class"] == "RedundantEmailAlertJob" }

    assert_not_nil(job, "The repeats should have enqueued an alert")
    about = job_kwargs(job)["about"]
    assert_includes(about, "Naming##{@naming.id}")
    assert_includes(about, "Observation##{@naming.observation_id}")
  end

  def test_alert_summarizes_a_long_record_list
    shown = RedundantEmailMonitor::RECORDS_SHOWN
    namings = Naming.order(:id).limit(shown + 3).to_a
    with_memory_cache do
      RedundantEmailMonitor::THRESHOLD.times { record(rolf, namings: namings) }
    end
    job = enqueued_jobs.find { |j| j["job_class"] == "RedundantEmailAlertJob" }

    assert_not_nil(job, "The repeats should have enqueued an alert")
    assert_match(/ and \d+ more\z/, job_kwargs(job)["about"])
  end

  # A recipient that is not a User is counted by address.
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

  def record(recipient, subject: "A repeated subject", namings: nil)
    RedundantEmailMonitor.record(
      mailer: "InatImportDigestMailer", recipient: recipient,
      subject: subject,
      about: { receiver: recipient, namings: namings || [@naming],
               total_observations: 1 }
    )
  end

  def job_kwargs(job)
    job["arguments"].last.except("_aj_ruby2_keywords", "_aj_symbol_keys")
  end

  def with_memory_cache(&block)
    Rails.stub(:cache, ActiveSupport::Cache::MemoryStore.new, &block)
  end
end
