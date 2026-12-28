# frozen_string_literal: true

require("test_helper")

class NameCompletionJobTest < ActiveJob::TestCase
  include GeneralExtensions
  include IndexFungorumStubHelpers

  def setup
    super
    MO.complete_names = true
    ActionMailer::Base.deliveries.clear
  end

  def teardown
    MO.complete_names = false
    super
  end

  def new_name(str)
    Name.new_name(Name.parse_name(str).params.merge(user: users(:rolf)))
  end

  # A saved Name, with the job its creation queued cleared.
  def saved_name(str)
    name = new_name(str)
    name.skip_notify = true
    name.save!
    clear_enqueued_jobs
    name
  end

  def created_emails(name)
    ActionMailer::Base.deliveries.select do |mail|
      mail.subject.include?("created #{name.real_text_name(name.user)}")
    end
  end

  def test_creating_a_name_queues_the_job
    name = new_name("Amanita muscaria")

    assert(name.save, "Could not create #{name.search_name}")

    assert_enqueued_with(job: NameCompletionJob,
                         args: [name.id,
                                { resolve_synonyms: true, announce: true }])
  end

  def test_editing_a_lookup_field_queues_the_job_without_synonyms
    name = saved_name("Amanita muscaria")

    name.update!(author: "L.")

    assert_enqueued_with(job: NameCompletionJob,
                         args: [name.id,
                                { resolve_synonyms: false, announce: false }])
  end

  def test_editing_an_incomplete_name_queues_the_job
    name = saved_name("Amanita muscaria")

    name.update!(notes: "Edited notes")

    assert_enqueued_with(job: NameCompletionJob,
                         args: [name.id,
                                { resolve_synonyms: false, announce: false }])
  end

  def test_editing_other_fields_of_a_complete_name_queues_nothing
    name = saved_name("Amanita muscaria")
    name.update_columns(icn_id: 161_267, author: "(L.) Lam.",
                        citation: "Encycl. Méth. Bot. 1(1): 111 (1783)")

    assert_no_enqueued_jobs(only: NameCompletionJob) do
      name.update!(notes: "Edited notes")
    end
  end

  def test_touching_an_incomplete_name_queues_nothing
    name = saved_name("Amanita muscaria")

    assert_no_enqueued_jobs(only: NameCompletionJob) do
      name.touch
    end
  end

  def test_viewing_an_incomplete_name_queues_nothing
    name = saved_name("Amanita muscaria")

    assert_no_enqueued_jobs(only: NameCompletionJob) do
      name.update_view_stats
    end
  end

  def test_the_completer_save_queues_nothing
    stub_if_amanita_muscaria
    name = saved_name("Amanita muscaria")

    NameCompletionJob.perform_now(name.id)

    queued = enqueued_jobs.select do |job|
      job[:job] == NameCompletionJob && job[:args].first == name.id
    end
    assert_not_nil(name.reload.icn_id, "The Name should be filled")
    assert_empty(queued, "Filling the Name should not queue it again")
  end

  def test_nothing_queued_when_turned_off
    MO.complete_names = false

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
  def test_new_classification_names_are_announced_by_their_jobs
    stub_if_amanita_muscaria
    name = saved_name("Amanita muscaria")

    NameCompletionJob.perform_now(name.id)

    %w[Agaricomycetes Amanitaceae].each do |text_name|
      created = Name.find_by(text_name:)
      assert_not_nil(created, "#{text_name} should be created")
      assert_enqueued_with(job: NameCompletionJob,
                           args: [created.id,
                                  { resolve_synonyms: true, announce: true }])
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
      perform_enqueued_jobs(
        only: [NameCompletionJob, ActionMailer::MailDeliveryJob]
      ) do
        NameCompletionJob.perform_later(name.id, announce: true)
      end
    end

    assert_requested(:get, %r{fungus\.asmx/NameSearch}, times: 3)
    assert_equal(1, created_emails(name).size,
                 "Giving up should still send the created email")
    assert_includes(log, "Stopped retrying NameCompletionJob",
                    "Active Job should log the job giving up")
    assert_nil(name.reload.icn_id, "Nothing should be filled")
  end

  def test_create_with_skip_notify_queues_no_announcement
    name = new_name("Amanita muscaria")
    name.skip_notify = true
    name.save!

    assert_enqueued_with(job: NameCompletionJob,
                         args: [name.id,
                                { resolve_synonyms: true, announce: false }])
  end

  def test_announcement_shows_the_filled_citation
    stub_if_amanita_muscaria
    name = saved_name("Amanita muscaria")

    perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
      NameCompletionJob.perform_now(name.id, announce: true)
    end
    created = created_emails(name)

    assert_equal(1, created.size, "The job should send one created email")
    url = Name.citation_url(name.reload.citation)
    assert_includes(created.first.body.to_s, "citation link : #{url}",
                    "The email should show the citation the job filled")
  end

  def test_no_announcement_unless_asked
    stub_if_amanita_muscaria
    name = saved_name("Amanita muscaria")

    perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
      NameCompletionJob.perform_now(name.id)
    end

    assert_empty(created_emails(name), "An edit should send no created email")
  end

  def test_announcement_sent_when_the_job_fails
    name = saved_name("Amanita muscaria")
    failing = Object.new
    def failing.complete = raise(ArgumentError.new("boom"))

    NameCompletion::Completer.stub(:new, failing) do
      perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
        assert_raises(ArgumentError) do
          NameCompletionJob.perform_now(name.id, announce: true)
        end
      end
    end

    assert_equal(1, created_emails(name).size,
                 "A failed job should still send the created email")
  end

  def test_merged_away_name_is_ignored
    assert_nil(NameCompletionJob.perform_now(-1),
               "A missing Name should be skipped")
  end
end
