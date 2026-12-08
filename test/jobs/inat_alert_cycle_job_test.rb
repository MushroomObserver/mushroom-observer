# frozen_string_literal: true

require("test_helper")

# The ten-minute alert cycle (#5416).
class InatAlertCycleJobTest < ActiveJob::TestCase
  include ActionMailer::TestHelper

  # Its own queue, so the maintenance jobs cannot delay the urgent half
  # (config/queue.yml).
  def test_enqueues_on_the_alerts_queue
    assert_enqueued_with(job: InatAlertCycleJob, queue: "alerts") do
      InatAlertCycleJob.perform_later
    end
  end

  def test_one_message_per_admin_for_the_cycle
    mary = users(:mary)
    alerts = [project_alert]
    scanner = fake_scanner({ mary => alerts })

    assert_enqueued_emails(1) do
      Inat::AlertScanner.stub(:new, scanner) { InatAlertCycleJob.perform_now }
    end
  end

  # One message per watched name per kind (#5677), so a subject line
  # can name what was found and say whether it is new or activity
  # on something already reported.
  def test_a_message_per_watched_name_and_kind
    mary = users(:mary)
    alerts = [
      project_alert,
      project_alert(remote_identification_id: "1000",
                    name: "Coprinus comatus var. ovatus"),
      project_alert(
        remote_identification_id: "1001",
        kind: ProjectAlert::OTHER_ACTIVITY
      ),
      project_alert(remote_identification_id: "1002",
                    remote_observation_id: "12346",
                    name: "Agaricus campestris",
                    target_name: "Agaricus campestris")
    ]
    scanner = fake_scanner({ mary => alerts })

    assert_enqueued_emails(3) do
      Inat::AlertScanner.stub(:new, scanner) { InatAlertCycleJob.perform_now }
    end
  end

  def test_nothing_to_say_sends_nothing
    assert_no_enqueued_emails do
      Inat::AlertScanner.stub(:new, fake_scanner({})) do
        InatAlertCycleJob.perform_now
      end
    end
  end

  # A cycle that could not read everything iNat had says so rather than
  # walking it for a quarter of an hour.
  def test_a_warning_is_raised_as_a_job_alert
    scanner = fake_scanner({}, warnings: ["too many pages"])
    raised = []
    job = InatAlertCycleJob.new
    job.define_singleton_method(:alert) { |message, **| raised << message }

    Inat::AlertScanner.stub(:new, scanner) { job.perform_now }

    assert_equal(["too many pages"], raised)
  end

  # The import half runs in this cycle, ahead of the messages, so a row
  # can say an observation is already on MO (#5831).
  def test_the_import_pass_runs_before_the_messages
    order = []
    pass = fake_pass
    scanner = fake_scanner({ users(:mary) => [project_alert] })

    Inat::AlertScanner.stub(:new, scanner) do
      Inat::ImportPass.stub(:run, -> { order << :imported and pass }) do
        ProjectAlert.stub(:deliver_scanned, ->(*) { order << :delivered }) do
          InatAlertCycleJob.perform_now
        end
      end
    end

    assert_equal([:imported, :delivered], order)
  end

  def test_an_import_warning_is_raised_as_a_job_alert
    pass = fake_pass(warnings: ["no service token installed"])
    raised = []
    job = InatAlertCycleJob.new
    job.define_singleton_method(:alert) { |message, **| raised << message }

    Inat::AlertScanner.stub(:new, fake_scanner({})) do
      Inat::ImportPass.stub(:run, pass) { job.perform_now }
    end

    assert_equal(["no service token installed"], raised)
  end

  def fake_pass(warnings: [], notes: [], started: 1, imported: 2)
    fake = Object.new
    fake.define_singleton_method(:warnings) { warnings }
    fake.define_singleton_method(:notes) { notes }
    fake.define_singleton_method(:started) { started }
    fake.define_singleton_method(:imported) { imported }
    fake
  end

  # Saved lookups are what the alert poll, the candidate count and an
  # import all read, so a cycle sweeps every project MO acts on at
  # iNaturalist -- an importing project included, which has no alert to
  # drive it.
  def test_an_importing_projects_missing_targets_are_queued
    project = projects(:rare_fungi_project)
    acting_row(project, importing: true)

    assert_enqueued_with(job: InatTargetLookupJob, args: [project]) do
      run_cycle
    end
  end

  def test_a_project_with_every_target_looked_up_queues_none
    project = projects(:rare_fungi_project)
    acting_row(project, importing: true)
    save_lookups(project)

    assert_no_enqueued_jobs(only: InatTargetLookupJob) { run_cycle }
  end

  # A row that neither imports nor alerts is not MO acting at
  # iNaturalist, so its targets are nothing to ask about.
  def test_a_row_that_does_neither_is_left_alone
    acting_row(projects(:rare_fungi_project), importing: false)

    assert_no_enqueued_jobs(only: InatTargetLookupJob) { run_cycle }
  end

  def run_cycle
    Inat::AlertScanner.stub(:new, fake_scanner({})) do
      InatAlertCycleJob.perform_now
    end
  end

  def acting_row(project, **args)
    ProjectExternalSite.create!(project: project,
                                external_site: external_sites(:inaturalist),
                                use_constraints: true, **args)
  end

  # The rows InatTargetLookupJob would save, without asking iNat.
  def save_lookups(project)
    (project.target_names + project.target_locations).each do |target|
      InatTargetLookup.record(
        target, 4242, version: Inat::TargetSearch.matching_version(target)
      )
    end
  end

  def project_alert(**args)
    ProjectAlert.create!(
      { project: projects(:rare_fungi_project),
        external_site: external_sites(:inaturalist),
        remote_identification_id: "999", remote_observation_id: "12345",
        name: "Coprinus comatus", target_name: "Coprinus comatus",
        kind: ProjectAlert::NEW_OBSERVATION,
        alerted_at: Time.zone.now }.merge(args)
    )
  end

  def fake_scanner(digests, warnings: [])
    fake = Object.new
    fake.define_singleton_method(:scan) { digests }
    fake.define_singleton_method(:alerts_sent) { digests.values.sum(&:size) }
    fake.define_singleton_method(:warnings) { warnings }
    fake
  end

  # One receiver's delivery failing cannot take the cycle down with it.
  def test_a_delivery_failure_is_logged_and_the_cycle_carries_on
    scanner = fake_scanner({ users(:mary) => [project_alert] })
    raiser = ->(**) { raise("no mail today") }
    logged = nil

    Inat::AlertScanner.stub(:new, scanner) do
      ProjectAlertMailer.stub(:build, raiser) do
        Rails.logger.stub(:error, ->(message) { logged = message }) do
          assert_nothing_raised { InatAlertCycleJob.perform_now }
        end
      end
    end

    assert_match(/no mail today/, logged)
  end
end
