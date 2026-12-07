# frozen_string_literal: true

# The alert half of the iNaturalist cycle (#5416), every ten minutes:
# poll for everything newly identified as a taxon some project watches,
# match it against each project, and send each admin one message for
# the cycle.
#
# On its own queue with its own worker (config/queue.yml), because the
# import half will hold a thread for minutes at a time and an alert is
# the half that is urgent.
#
# A peak run can outlast the cycle that started it, so the concurrency
# guard is explicit, and its duration is well above ten minutes --
# Solid Queue's default is three, which would leave the limit
# unenforced. Discarding costs nothing: the watermark advances only
# when a run finishes, so whatever a discarded cycle would have found
# is found by the next one.
class InatAlertCycleJob < ApplicationJob
  queue_as :alerts

  limits_concurrency(to: 1, key: "inat_alert_cycle", duration: 30.minutes,
                     on_conflict: :discard)

  def perform
    look_up_missing_targets
    scanner = Inat::AlertScanner.new
    digests = scanner.scan
    ProjectAlert.deliver_scanned(digests)
    log("InatAlertCycleJob: #{scanner.alerts_sent} alerts, " \
        "#{digests.size} recipients")
    scanner.warnings.each { |message| alert(message) }
  end

  private

  # Every project MO acts on at iNaturalist wants its targets looked
  # up, not the alerting ones alone: an importing project's candidate
  # count and the search an import runs read the same lookups. This is
  # the sweep that finds a target with no saved lookup; the nightly job
  # re-confirms the lookups that are there.
  def look_up_missing_targets
    acting_projects.each do |project|
      next if Inat::ConstraintMapper.new(project).complete?

      InatTargetLookupJob.perform_later(project)
    end
  end

  def acting_projects
    ProjectExternalSite.acting.
      where(external_site: ExternalSite.inaturalist).
      includes(project: [:target_names, :target_locations]).
      map(&:project)
  end
end
