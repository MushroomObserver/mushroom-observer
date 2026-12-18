# frozen_string_literal: true

require("test_helper")

# One set of digests per completed action (#5721).
class ProjectAlert::CollectorTest < UnitTestCase
  include ActiveJob::TestHelper

  def setup
    super
    @project = projects(:rare_fungi_project)
    @project.update!(start_date: nil, end_date: nil)
    @project.alerts_for(users(:mary), true)
    @target = names(:coprinus_comatus)
    @burbank = locations(:burbank)
  end

  # An action that watches nothing sends nothing, so each test says
  # what the action was.
  def act(&block)
    ProjectAlert::Collector.around(&block)
  end

  def new_observation(name: @target, location: @burbank, user: users(:rolf),
                      date: Time.zone.today)
    Observation.create!(user: user, when: date,
                        location: location, where: location.name,
                        name: name, text_name: name.text_name)
  end

  # How many times the block asked which projects alert. The scope is
  # the only query naming alert_recipient_ids.
  def count_alerting_queries(&block)
    count = 0
    callback = lambda do |*, payload|
      count += 1 if payload[:sql].include?("alert_recipient_ids")
    end
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record",
                                            &block)
    count
  end

  def test_an_observation_of_a_watched_name_alerts_the_subscriber
    obs = nil
    assert_difference("ProjectAlert.count", 1) do
      act { obs = new_observation }
    end

    alert = ProjectAlert.find_by(observation: obs)

    assert_equal(@project, alert.project)
    assert_equal(@target.text_name, alert.target_name)
    assert(alert.new_observation?)
    assert_enqueued_jobs(1, only: ActionMailer::MailDeliveryJob)
  end

  # An import writes the rows and tells nobody: whoever ran it knows
  # what it brought in, while the rows are what a later move off a
  # watched name reads as activity on (#5705).
  def test_recording_without_mailing_writes_the_row_and_mails_nobody
    obs = nil
    assert_difference("ProjectAlert.count", 1) do
      assert_no_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
        obs = ProjectAlert::Collector.around(mail: false) do
          new_observation
        end
      end
    end

    assert_equal(@target.text_name,
                 ProjectAlert.find_by(observation: obs).target_name)
  end

  # Outside a watched place, or under a name nobody watches, there is
  # nothing to say.
  def test_an_observation_elsewhere_alerts_nobody
    assert_no_difference("ProjectAlert.count") do
      act { new_observation(location: locations(:nybg_location)) }
    end
  end

  def test_an_observation_of_another_name_alerts_nobody
    assert_no_difference("ProjectAlert.count") do
      act { new_observation(name: names(:peltigera)) }
    end
  end

  def test_a_project_nobody_subscribed_to_alerts_nobody
    @project.alerts_for(users(:mary), false)

    assert_no_difference("ProjectAlert.count") do
      act { new_observation }
    end
  end

  # One action, one row: posting an observation and proposing the name
  # on it is one thing somebody did.
  def test_an_observation_and_its_naming_alert_once
    assert_difference("ProjectAlert.count", 1) do
      act do
        obs = new_observation(name: names(:fungi))
        Naming.create!(observation: obs, user: users(:rolf), name: @target)
      end
    end

    assert_enqueued_jobs(1, only: ActionMailer::MailDeliveryJob)
  end

  # A name proposed on an observation posted earlier is news, since
  # the project had not heard about it.
  def test_a_naming_on_an_older_observation_alerts
    obs = act { new_observation(name: names(:fungi)) }

    assert_difference("ProjectAlert.count", 1) do
      act do
        Naming.create!(observation: obs, user: users(:rolf), name: @target)
      end
    end

    assert(ProjectAlert.find_by(observation: obs).new_observation?)
  end

  # A comment on an observation the project was told about is the
  # later activity it hears about.
  def test_a_comment_on_a_reported_observation_is_activity
    obs = act { new_observation }

    assert_difference("ProjectAlert.count", 1) do
      act do
        Comment.create!(target: obs, user: users(:rolf),
                        summary: "Worth a voucher", comment: "Please collect")
      end
    end

    alert = ProjectAlert.where(observation: obs).order(:id).last

    assert_equal(ProjectAlert::OTHER_ACTIVITY, alert.kind)
  end

  # An observation whose name has moved off the watched one is still
  # worth hearing about: the project was told about it, and what
  # happens next is its business.
  def test_a_comment_after_the_name_moved_is_activity
    obs = act { new_observation }
    obs.update!(name: names(:peltigera), text_name: "Peltigera")

    assert_difference("ProjectAlert.count", 1) do
      act do
        Comment.create!(target: obs, user: users(:rolf),
                        summary: "Still worth it?", comment: "What was it?")
      end
    end

    alert = ProjectAlert.where(observation: obs).order(:id).last

    assert_equal(ProjectAlert::OTHER_ACTIVITY, alert.kind)
    assert_equal(@target.text_name, alert.target_name)
  end

  # The project may have heard about it from iNaturalist rather than
  # from here, which a comment on it is activity on just the same.
  def test_a_comment_on_an_imported_observation_is_activity
    obs = act { new_observation(name: names(:peltigera)) }
    ExternalLink.create!(user: users(:rolf), target: obs,
                         external_site: external_sites(:inaturalist),
                         external_id: "12345")
    ProjectAlert.record(
      project: @project, external_site: external_sites(:inaturalist),
      identification: { id: 777, name: @target.text_name },
      observation: { id: 12_345, observed_on: obs.when },
      target_name: @target.text_name
    )

    assert_difference("ProjectAlert.count", 1) do
      act do
        Comment.create!(target: obs, user: users(:rolf),
                        summary: "Seen this?", comment: "Worth a look")
      end
    end

    alert = ProjectAlert.where(observation: obs).order(:id).last

    assert_equal(ProjectAlert::OTHER_ACTIVITY, alert.kind)
    assert_equal(@target.text_name, alert.target_name)
  end

  # An observation the project holds is its business, so a comment on
  # it is activity even when nothing has been reported about it yet.
  def test_a_comment_on_a_project_observation_is_activity
    obs = act { new_observation }
    ProjectAlert.delete_all
    @project.add_observation(obs)

    assert_difference("ProjectAlert.count", 1) do
      act do
        Comment.create!(target: obs, user: users(:rolf),
                        summary: "Seen this?", comment: "Worth a look")
      end
    end

    alert = ProjectAlert.where(observation: obs).order(:id).last

    assert_equal(ProjectAlert::OTHER_ACTIVITY, alert.kind)
    assert_equal(@target.text_name, alert.target_name)
  end

  # Joining the project is part of posting it, so the observation is
  # still news.
  def test_an_observation_added_to_the_project_as_it_is_posted_is_new
    obs = nil

    act do
      obs = new_observation
      @project.add_observation(obs)
    end

    alert = ProjectAlert.where(observation: obs).order(:id).last

    assert_equal(ProjectAlert::NEW_OBSERVATION, alert.kind)
  end

  # A project that reviewed an observation and left it out hears no
  # more about it -- the DNA came back and it was not what they
  # thought.
  def test_an_excluded_observation_alerts_nobody
    obs = act { new_observation }
    @project.exclude_observation(obs)

    assert_no_difference("ProjectAlert.count") do
      act do
        Comment.create!(target: obs, user: users(:rolf),
                        summary: "Still?", comment: "What came back?")
      end
    end
  end

  # A name proposed on an observation the project was told about is
  # activity on it, whichever name it is.
  def test_a_naming_of_another_name_on_a_reported_observation_is_activity
    obs = act { new_observation }

    assert_difference("ProjectAlert.count", 1) do
      act do
        Naming.create!(observation: obs, name: names(:peltigera),
                       user: users(:rolf))
      end
    end

    alert = ProjectAlert.where(observation: obs).order(:id).last

    assert_equal(ProjectAlert::OTHER_ACTIVITY, alert.kind)
    assert_equal(@target.text_name, alert.target_name)
  end

  def test_a_comment_on_an_unreported_observation_alerts_nobody
    obs = act { new_observation(name: names(:peltigera)) }

    assert_no_difference("ProjectAlert.count") do
      act do
        Comment.create!(target: obs, user: users(:rolf),
                        summary: "Hello", comment: "Nothing to do with it")
      end
    end
  end

  # An import mirrors what iNaturalist alerted on there already.
  def test_a_suppressed_action_alerts_nobody
    assert_no_difference("ProjectAlert.count") do
      act { ProjectAlert.suppress { new_observation } }
    end
  end

  # An action that raised rolled its records back, so there is nothing
  # to tell anyone about.
  def test_a_failed_action_sends_nothing
    assert_raises(RuntimeError) do
      act do
        new_observation
        raise("boom")
      end
    end

    assert_no_enqueued_jobs(only: ActionMailer::MailDeliveryJob)
  end

  # Nested blocks belong to the outer action, so a save inside a job
  # inside a request does not flush twice.
  def test_nested_actions_deliver_once
    act do
      act { new_observation }

      # An inner block leaves delivery to the outer one.
      assert_no_enqueued_jobs(only: ActionMailer::MailDeliveryJob)
    end

    assert_enqueued_jobs(1, only: ActionMailer::MailDeliveryJob)
  end

  # Nobody collects outside an action, so a console or a script
  # changing a record mails no one.
  def test_a_change_outside_an_action_sends_nothing
    assert_no_difference("ProjectAlert.count") do
      new_observation
    end
  end

  def test_a_subscriber_who_wants_no_email_gets_none
    users(:mary).update!(no_emails: true)

    act { new_observation }

    assert_no_enqueued_jobs(only: ActionMailer::MailDeliveryJob)
  end

  # A data field filled in or the location changing on an observation
  # the project was told about is activity on it (#5878), all in one
  # row.
  def test_an_edit_to_a_reported_observation_is_activity
    obs = act { new_observation }

    assert_difference("ProjectAlert.count", 1) do
      act do
        obs.update!(notes: { DNA_Barcode_ITS: "ACGT" })
        obs.update!(lat: 34.18, lng: -118.31)
      end
    end

    alert = ProjectAlert.where(observation: obs).order(:id).last

    assert_nil(alert.target)
    assert_equal(ProjectAlert::OTHER_ACTIVITY, alert.kind)
    assert_equal(@target.text_name, alert.target_name)
    assert_equal(
      [:email_project_alert_what_field_filled.l(field: "DNA Barcode ITS"),
       :email_project_alert_what_location_precise.l].join("; "),
      alert.activity_phrase
    )
  end

  def test_an_edit_to_an_unreported_observation_alerts_nobody
    obs = observations(:minimal_unknown_obs)

    assert_no_difference("ProjectAlert.count") do
      act { obs.update!(notes: { DNA_Barcode_ITS: "ACGT" }) }
    end
  end

  # An observation of the project's is its business, the way a comment
  # on one is.
  def test_an_edit_to_a_project_observation_is_activity
    obs = new_observation
    @project.add_observation(obs)

    assert_difference("ProjectAlert.count", 1) do
      act { obs.update!(notes: { DNA_Barcode_ITS: "ACGT" }) }
    end
  end

  # Filling in what the first save left out, in the action that creates
  # the observation, is not an edit to anything a project knew.
  def test_saves_in_the_creating_action_are_not_edits
    obs = act do
      new_observation.tap { |o| o.update!(notes: { DNA_Barcode_ITS: "A" }) }
    end

    alert = ProjectAlert.find_by(observation: obs)

    assert(alert.new_observation?)
    assert_nil(alert.edits)
  end

  # A merge renames where an observation is rather than moving it.
  def test_a_location_merge_alerts_nobody
    obs = act { new_observation }
    survivor = locations(:albion)

    assert_no_difference("ProjectAlert.count") do
      act { survivor.merge(users(:rolf), obs.location) }
    end
  end

  # An import flushes hundreds of observations at once, so the cost of
  # asking which projects alert belongs to the flush, not to each
  # observation in it.
  def test_the_alerting_projects_are_asked_for_once_per_flush
    one = count_alerting_queries { act { new_observation } }
    three = count_alerting_queries do
      act { 3.times { new_observation } }
    end

    assert_equal(1, one, "The flush should ask once")
    assert_equal(one, three,
                 "Asking which projects alert should not scale with " \
                 "the number of observations in the flush")
  end

  # The MO half of adding what matches a project without anyone
  # starting it: it rides this flush rather than a timer, since MO
  # knows as it happens (#5853).
  def test_a_project_asking_for_it_takes_in_what_the_action_turned_up
    @project.update!(add_automatically: true)

    obs = act { new_observation }

    row = ProjectObservation.find_by(project: @project, observation: obs)

    assert_not_nil(row, "The project should have taken it in")
    assert(row.unreviewed, "What arrives unattended arrives unreviewed")
  end

  def test_a_project_that_did_not_ask_takes_nothing_in
    obs = act { new_observation }

    assert_nil(ProjectObservation.find_by(project: @project,
                                          observation: obs))
  end

  # Something the action turned up that the project does not watch.
  def test_an_observation_that_does_not_match_stays_out
    @project.update!(add_automatically: true)

    obs = act { new_observation(name: names(:peltigera)) }

    assert_nil(ProjectObservation.find_by(project: @project,
                                          observation: obs))
  end

  # An edit that brings an Observation into range is the arrival a
  # project adding automatically is waiting for (#5853).
  def test_an_edit_into_range_is_taken_in
    @project.update!(add_automatically: true,
                     start_date: Time.zone.today - 7,
                     end_date: Time.zone.today)
    obs = act { new_observation(date: Time.zone.today - 30) }

    assert_nil(ProjectObservation.find_by(project: @project,
                                          observation: obs),
               "A date outside the range should stay out")

    act { obs.update!(when: Time.zone.today) }

    row = ProjectObservation.find_by(project: @project, observation: obs)

    assert_not_nil(row, "The project should have taken it in")
    assert(row.unreviewed, "What arrives unattended arrives unreviewed")
  end

  # An edit that leaves what a project matches on alone.
  def test_an_edit_of_something_else_is_not_an_arrival
    @project.update!(add_automatically: true)
    obs = act { new_observation(name: names(:peltigera)) }

    act { obs.update!(notes: { Other: "a note" }) }

    assert_nil(ProjectObservation.find_by(project: @project,
                                          observation: obs))
  end

  # The digests speak for what someone did; an edit is not an arrival.
  def test_an_edit_into_range_alerts_nobody
    @project.update!(add_automatically: true)
    obs = act { new_observation(name: names(:peltigera)) }

    assert_no_difference("ProjectAlert.count") do
      act { obs.update!(name: @target, text_name: @target.text_name) }
    end
  end

  # A Comment on an Observation made before the project asked is
  # activity, not an arrival.
  def test_a_comment_on_an_older_observation_does_not_take_it_in
    obs = new_observation
    @project.update!(add_automatically: true)

    act do
      Comment.create!(target: obs, user: users(:rolf),
                      summary: "Older one", comment: "Still here")
    end

    assert_nil(ProjectObservation.find_by(project: @project,
                                          observation: obs))
  end

  # Excluding is how a project says it looked at one and left it out.
  def test_an_excluded_observation_is_not_taken_back_in
    @project.update!(add_automatically: true)
    obs = new_observation
    @project.exclude_observation(obs)

    act do
      Naming.create!(observation: obs, user: users(:rolf),
                     name: @target)
    end

    assert_nil(ProjectObservation.find_by(project: @project,
                                          observation: obs))
  end
end
