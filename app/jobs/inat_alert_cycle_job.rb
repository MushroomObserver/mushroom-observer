# frozen_string_literal: true

# The alert half of the iNaturalist cycle (#5416), every ten minutes:
# poll for everything newly identified as a taxon some project watches,
# match it against each project, and send each admin one message for
# the cycle.
#
# The import half runs here too, between the scan and the delivery, so
# a message can say an observation is already on MO (#5831). It starts
# one batch per project and leaves the rest to the continuation jobs
# the import enqueues for itself, which keeps the cycle's own share to
# a minute or two: an observation costs about 8 seconds to import.
#
# On its own queue with its own worker (config/queue.yml), because an
# alert is the urgent half of the cycle.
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
    scanner = Inat::AlertScanner.new
    digests = scanner.scan
    pass = Inat::ImportPass.run
    ProjectAlert.deliver_scanned(digests)
    log("InatAlertCycleJob: #{scanner.alerts_sent} alerts, " \
        "#{digests.size} recipients, #{pass.imported} imported from " \
        "#{pass.started} project(s)")
    (scanner.warnings + pass.warnings).each { |message| alert(message) }
  end
end
