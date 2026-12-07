# frozen_string_literal: true

# Asks iNaturalist how many observations an import would bring in,
# stores the number on the project's row, and replaces the count region
# on whatever page is open.
#
# A page shows the stored number and its date rather than asking iNat
# while someone waits, so this is what makes the number current: the
# Updates tab's Refresh Count button, a saved configuration change, and
# the end of a run of target lookups all queue it.
#
# On the default queue rather than inat_lookups: that pool runs one
# thread and InatTargetLookupJob can hold it for an hour, which is no
# wait to put a button click behind. One query per click is far inside
# iNat's pace.
class InatCandidateCountJob < ApplicationJob
  queue_as :default

  # A second click while the first is still being answered would ask
  # iNat the same question.
  limits_concurrency(to: 1, key: ->(site) { "inat_count_#{site.id}" },
                     duration: 10.minutes, on_conflict: :discard)

  def self.stream(project)
    [project, :inat_candidate_count]
  end

  # An unsaved row has nowhere to store an answer, and an unconfigured
  # one describes no search.
  def self.count_later(project_site)
    return unless project_site&.persisted? && project_site.configured?

    perform_later(project_site)
  end

  def perform(project_site)
    candidates = Inat::CandidateCount.ask(project_site: project_site)
    broadcast(project_site, candidates)
  end

  private

  # Both tabs render Projects::Candidates under this id, so one replace
  # answers whichever is open.
  def broadcast(project_site, candidates)
    view = Views::Controllers::Projects::Candidates.new(
      candidates: candidates, import_limit: project_site.import_limit
    )
    Turbo::StreamsChannel.broadcast_replace_to(
      self.class.stream(project_site.project),
      target: Views::Controllers::Projects::Candidates::REGION_ID,
      html: ApplicationController.renderer.render(view, layout: false)
    )
  end
end
