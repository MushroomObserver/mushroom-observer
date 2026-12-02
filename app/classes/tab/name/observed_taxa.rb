# frozen_string_literal: true

# "Site stats: observed taxa" link -- the Names index filtered to
# names with observations, replacing the old full-site checklist
# page (see issue #5814 for why).
class Tab::Name::ObservedTaxa < Tab::Base
  def title
    :site_stats_observed_taxa.t
  end

  def path
    names_path(has_observations: true)
  end
end
