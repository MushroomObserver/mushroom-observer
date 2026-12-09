# frozen_string_literal: true

require("test_helper")

class Inat::ImportDigestTest < UnitTestCase
  include ActiveJob::TestHelper

  def setup
    super
    # Start from a clean notification slate so only the recipients we add
    # below are notified: no trackers, no name/observation interests, and
    # the observation owner is the namer (so the owner is excluded).
    # ActionMailer::Base.deliveries isn't auto-cleared between tests in
    # this process, so a truncation test's `perform_enqueued_jobs` run
    # would otherwise find a stray mail left by an earlier test.
    ActionMailer::Base.deliveries.clear
    NameTracker.all.map(&:destroy)
    Interest.where(target_type: %w[Name Observation]).destroy_all
    @import = inat_imports(:rolf_inat_import)
    # The digest covers the namings this run created, so the run has to
    # have a start time the namings below fall after.
    @import.update!(started_at: 1.minute.ago)
    @name = names(:agaricus_campestris)
    @obs = observations(:coprinus_comatus_obs)
    @obs.update_columns(inat_import_id: @import.id, user_id: mary.id)
    # Drop this observation's fixture namings so the digest sees only the
    # single naming we create below (delete_all skips callbacks/emails).
    Naming.where(observation_id: @obs.id).delete_all
    @naming = Naming.suppress_notifications do
      Naming.create!(observation: @obs, name: @name, user: mary)
    end
  end

  def test_delivers_one_digest_per_interested_user
    Interest.create!(target: @name, user: katrina, state: true)

    assert_enqueued_jobs(1, only: ActionMailer::MailDeliveryJob) do
      Inat::ImportDigest.deliver_for(@import)
    end
  end

  def test_skips_users_who_opted_out_of_email
    katrina.update!(no_emails: true)
    Interest.create!(target: @name, user: katrina, state: true)

    assert_no_enqueued_jobs do
      Inat::ImportDigest.deliver_for(@import)
    end
  end

  def test_no_digest_when_no_one_is_interested
    assert_no_enqueued_jobs do
      Inat::ImportDigest.deliver_for(@import)
    end
  end

  # A project's automatic import reuses one record for every pass, so a
  # digest covering the record's whole history re-mails the same
  # observations every cycle.
  def test_skips_namings_an_earlier_pass_created
    Interest.create!(target: @name, user: katrina, state: true)
    @naming.update_columns(created_at: 1.hour.ago)

    assert_no_enqueued_jobs do
      Inat::ImportDigest.deliver_for(@import)
    end
  end

  def test_no_digest_when_the_import_has_no_start_time
    Interest.create!(target: @name, user: katrina, state: true)
    @import.update!(started_at: nil)

    assert_no_enqueued_jobs do
      Inat::ImportDigest.deliver_for(@import)
    end
  end

  def test_skips_whoever_started_the_import
    @import.update!(user: katrina)
    Interest.create!(target: @name, user: katrina, state: true)

    assert_no_enqueued_jobs do
      Inat::ImportDigest.deliver_for(@import)
    end
  end

  # mary owns the observation and proposed nothing: she hears about it
  # through her naming-email preference, not through an Interest.
  def test_observation_owner_gets_the_owner_wording
    propose_by(dick)
    mary.update!(email_html: true)

    mail = deliver_to(mary)

    assert_not_nil(mail, "The observation's owner should get a digest")
    assert_equal(subject_for(:email_subject_inat_import_digest_owner),
                 mail.subject)
  end

  def test_owner_who_also_follows_the_name_gets_the_interest_wording
    propose_by(dick)
    Interest.create!(target: @name, user: mary, state: true)
    mary.update!(email_html: true)

    mail = deliver_to(mary)

    assert_not_nil(mail, "The observation's owner should get a digest")
    assert_equal(subject_for(:email_subject_inat_import_digest),
                 mail.subject,
                 "Following the name is the stronger reason of the two")
  end

  def test_truncates_when_over_the_cap_and_reports_true_total
    second_obs = observations(:minimal_unknown_obs)
    second_obs.update_columns(inat_import_id: @import.id, user_id: mary.id)
    Naming.suppress_notifications do
      Naming.create!(observation: second_obs, name: @name, user: mary)
    end
    katrina.update!(email_html: true)
    Interest.create!(target: @name, user: katrina, state: true)

    mail = with_max_digest_observations(1) do
      perform_enqueued_jobs do
        Inat::ImportDigest.deliver_for(@import)
      end
      ActionMailer::Base.deliveries.find { |m| m.to.include?(katrina.email) }
    end

    assert_not_nil(mail, "Katrina should still have received a digest")
    assert_includes(mail.subject, "2",
                    "Subject should report the true total, not the " \
                    "capped count")
    body = mail.body.to_s
    # Scope to the observation list -- the "handy links" section at the
    # bottom of the email is also a <ul><li>...</li></ul>.
    observation_items = Nokogiri::HTML5(body).css("ul:not([type]) li")
    assert_equal(1, observation_items.size,
                 "Digest body should list only the capped number of " \
                 "observations")
    assert_includes(
      body, :email_inat_import_digest_truncated.l(shown: 1, count: 2),
      "Truncated digest should tell the recipient it was truncated"
    )
  end

  def test_does_not_truncate_at_or_under_the_cap
    katrina.update!(email_html: true)
    Interest.create!(target: @name, user: katrina, state: true)

    mail = with_max_digest_observations(1) do
      perform_enqueued_jobs do
        Inat::ImportDigest.deliver_for(@import)
      end
      ActionMailer::Base.deliveries.find { |m| m.to.include?(katrina.email) }
    end

    assert_not_nil(mail, "Katrina should have received a digest")
    body = mail.body.to_s
    truncated_text = :email_inat_import_digest_truncated.l(shown: 1, count: 1)
    assert_not_includes(
      body, truncated_text,
      "An untruncated digest should not carry a truncation note"
    )
  end

  def test_isolates_one_users_mailer_failure_from_the_rest
    Interest.create!(target: @name, user: katrina, state: true)
    Interest.create!(target: @name, user: dick, state: true)
    original_build = InatImportDigestMailer.method(:build)
    failing_build = lambda do |receiver:, **kwargs|
      raise(StandardError.new("boom")) if receiver == katrina

      original_build.call(receiver:, **kwargs)
    end

    # Dick's digest should still be enqueued even though Katrina's
    # mailer build raised. Capture the rescue's Rails.logger.error call
    # instead of letting it through -- the test logger writes to
    # $stdout, so the deliberate "boom" otherwise dumps into the
    # suite's console output looking like a failure elsewhere.
    logged = nil
    Rails.logger.stub(:error, ->(msg) { logged = msg }) do
      assert_enqueued_jobs(1, only: ActionMailer::MailDeliveryJob) do
        InatImportDigestMailer.stub(:build, failing_build) do
          Inat::ImportDigest.deliver_for(@import)
        end
      end
    end
    assert_includes(logged, "boom")
  end

  private

  # Replace the setup's naming with one from another user, so the
  # observation's owner is not the person who proposed the name.
  def propose_by(user)
    Naming.where(id: @naming.id).delete_all
    @naming = Naming.suppress_notifications do
      Naming.create!(observation: @obs, name: @name, user: user)
    end
  end

  def deliver_to(user)
    perform_enqueued_jobs { Inat::ImportDigest.deliver_for(@import) }
    ActionMailer::Base.deliveries.find { |m| m.to.include?(user.email) }
  end

  def subject_for(tag)
    "[MO] #{tag.l(count: 1)}"
  end

  def with_max_digest_observations(value)
    original = Inat::ImportDigest::MAX_DIGEST_OBSERVATIONS
    Inat::ImportDigest.send(:remove_const, :MAX_DIGEST_OBSERVATIONS)
    Inat::ImportDigest.const_set(:MAX_DIGEST_OBSERVATIONS, value)
    yield
  ensure
    Inat::ImportDigest.send(:remove_const, :MAX_DIGEST_OBSERVATIONS)
    Inat::ImportDigest.const_set(:MAX_DIGEST_OBSERVATIONS, original)
  end
end
