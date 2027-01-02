# frozen_string_literal: true

module Views::Controllers::Projects::CollectorReviews
  # Collector strings with their Observations and slip reads, with
  # nothing to check.
  class EntryTable < Views::Base
    include EntryCells

    prop :entries, _Array(::Project::CollectorReview::Entry)

    def view_template
      Table(@entries, variant: :striped, id: "collector_review_entries") do |t|
        t.column(:collector_review_text.l) { |entry| plain(entry.text) }
        t.column(:observations.ti) { |entry| render_observations(entry) }
        t.column(:collector_review_slips.l) { |entry| render_slips(entry) }
      end
    end
  end
end
