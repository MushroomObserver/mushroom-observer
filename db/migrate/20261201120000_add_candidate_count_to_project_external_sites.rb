# frozen_string_literal: true

# Where the count of what an import would bring in lives, so a page can
# show a number without asking iNat while someone waits. The timestamp
# is what the page shows alongside it, since a stored number is only as
# good as when it was last confirmed.
#
# One ALTER for both columns, per .claude/rules/migration_cost.md; the
# table holds one row per project per site.
class AddCandidateCountToProjectExternalSites < ActiveRecord::Migration[7.2]
  def change
    change_table(:project_external_sites, bulk: true) do |t|
      t.integer(:candidate_count)
      t.datetime(:candidate_count_checked_at)
    end
  end
end
