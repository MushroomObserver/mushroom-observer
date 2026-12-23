# frozen_string_literal: true

require("test_helper")

class NameCompletionJobTest < ActiveJob::TestCase
  include GeneralExtensions
  include IndexFungorumStubHelpers

  def setup
    super
    MO.complete_names_from_index_fungorum = true
  end

  def teardown
    MO.complete_names_from_index_fungorum = false
    super
  end

  def new_name(str)
    Name.new_name(Name.parse_name(str).params.merge(user: users(:rolf)))
  end

  def test_creating_a_name_queues_the_job
    name = new_name("Amanita muscaria")

    assert(name.save, "Could not create #{name.search_name}")

    assert_enqueued_with(job: NameCompletionJob, args: [name.id])
  end

  def test_nothing_queued_when_turned_off
    MO.complete_names_from_index_fungorum = false

    assert_no_enqueued_jobs(only: NameCompletionJob) do
      new_name("Amanita muscaria").save
    end
  end

  def test_nothing_queued_for_a_name_if_cannot_hold
    assert_no_enqueued_jobs(only: NameCompletionJob) do
      NameCompletionJob.complete_later(names(:amanita_baccata_arora))
    end
  end

  def test_filled_name_sends_no_ambiguity_email
    stub_if_amanita_muscaria
    name = new_name("Amanita muscaria")
    name.skip_notify = true
    name.save!

    perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
      NameCompletionJob.perform_now(name.id)
    end
    unclear = ActionMailer::Base.deliveries.select do |mail|
      mail.subject.include?("Index Fungorum match unclear")
    end

    assert_empty(unclear, "A filled Name should send no ambiguity email")
    assert_not_nil(name.reload.icn_id, "The Name should be filled")
  end

  # Fixtures lack Agaricomycetes and Amanitaceae.
  def test_new_classification_names_email_the_webmaster
    stub_if_amanita_muscaria
    name = new_name("Amanita muscaria")
    name.skip_notify = true
    name.save!

    perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
      NameCompletionJob.perform_now(name.id)
    end
    subjects = ActionMailer::Base.deliveries.map(&:subject)

    %w[Agaricomycetes Amanitaceae].each do |text_name|
      assert(subjects.any? { |subject| subject.include?(text_name) },
             "The webmaster should hear that #{text_name} was created")
    end
  end

  def test_ambiguous_name_emails_the_webmaster
    stub_if_name_search("Amanita", "name_search_amanita")
    genus = names(:amanita)
    genus.update!(deprecated: true)

    assert_enqueued_jobs(1, only: ActionMailer::MailDeliveryJob) do
      NameCompletionJob.perform_now(genus.id)
    end
    assert_nil(genus.reload.icn_id, "Nothing should be filled")
  end

  def test_ambiguity_email_lists_the_candidates
    stub_if_name_search("Amanita", "name_search_amanita")
    genus = names(:amanita)
    genus.update!(deprecated: true)

    perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
      NameCompletionJob.perform_now(genus.id)
    end
    mail = ActionMailer::Base.deliveries.last

    assert_equal([MO.webmaster_email_address], mail.to,
                 "The email should go to the webmaster")
    assert_match("Amanita", mail.subject, "The subject should name the Name")
    body = mail.body.to_s
    assert_match("/names/#{genus.id}", body, "The body should link the Name")
    [17_043, 17_044, 17_045].each do |record_number|
      assert_match("RecordID=#{record_number}", body,
                   "The body should link IF record #{record_number}")
    end
  end

  def test_gives_up_after_three_failures
    stub_request(:get, %r{fungus\.asmx/NameSearch}).to_return(status: 503)
    name = new_name("Amanita muscaria")
    name.skip_notify = true
    name.save!

    log = with_captured_logger do
      perform_enqueued_jobs(only: NameCompletionJob) do
        NameCompletionJob.perform_later(name.id)
      end
    end

    assert_requested(:get, %r{fungus\.asmx/NameSearch}, times: 3)
    assert_includes(log, "Stopped retrying NameCompletionJob",
                    "Active Job should log the job giving up")
    assert_nil(name.reload.icn_id, "Nothing should be filled")
  end

  def test_merged_away_name_is_ignored
    assert_nil(NameCompletionJob.perform_now(-1),
               "A missing Name should be skipped")
  end
end
