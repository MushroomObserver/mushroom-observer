# frozen_string_literal: true

# Where a project's automatic import has walked to (#5416): the iNat
# observation id the last cycle reached, and 0 once the walk has
# covered the project's candidates. Without it every cycle restarted
# the walk, re-reading the candidates MO declines -- an observation
# with no date, or one MO already holds that carries no back-link --
# at a page of ten per request, every ten minutes.
class AddWalkCursorToInatImports < ActiveRecord::Migration[7.2]
  def change
    add_column(:inat_imports, :walk_cursor, :bigint, default: 0,
                                                     null: false)
  end
end
