# frozen_string_literal: true

# The import that follows turning automatic importing on for a project
# (#5853). The ten-minute cycle walks a batch a project a cycle, which
# is how a project stays current; what a project admin has just agreed
# to is the number the modal quoted, so this walks the whole search in
# one run, the way an import they start by hand does.
#
# On the default queue with the manual imports rather than on alerts,
# where the cycle runs one thread: a backfill of thousands would hold
# every project's cycle behind it.
class InatAutoImportStartJob < ApplicationJob
  queue_as :default

  # A second press while the first run is going would walk the same
  # search.
  limits_concurrency(to: 1, key: ->(site) { "inat_auto_start_#{site.id}" },
                     duration: 2.hours, on_conflict: :discard)

  def perform(project_site)
    return unless project_site.reload.auto_import?

    Inat::ImportPass.run(only: project_site, single_batch: false)
  end
end
