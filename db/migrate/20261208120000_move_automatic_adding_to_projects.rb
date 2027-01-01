# frozen_string_literal: true

# Adding observations unattended gets a switch per source (#5853).
# `projects.add_automatically` is MO's: a project with no external
# site adds its matching candidates the same way, so that switch
# cannot live on `project_external_sites`. Project admins set it.
# iNaturalist keeps `project_external_sites.auto_import`, which a
# project admin turns on from the iNaturalist panel.
#
# `project_observations.unreviewed` is the other half: a tuple is
# unreviewed when something automatic made it, so a coordinator can
# see what arrived without being asked. Everything already there was
# added by a person or by a field slip code, hence the false default.
#
# Two columns go. `use_constraints` off searched the sister
# iNaturalist project without narrowing by what the MO project is
# about, which is the flood this release guards against, and a project
# with no constraints searches the same either way -- so the search
# always follows the constraints now. `import_limit` is a flat 10,000
# in `Inat::Constants` instead of a per-row number.
#
# `auto_import` stays: it is iNaturalist's switch, and the new
# project column is MO's.
class MoveAutomaticAddingToProjects < ActiveRecord::Migration[7.2]
  def up
    add_column(:projects, :add_automatically, :boolean,
               default: false, null: false)
    add_column(:project_observations, :unreviewed, :boolean,
               default: false, null: false)
    change_table(:project_external_sites, bulk: true) do |t|
      t.remove(:use_constraints, :import_limit)
    end
  end

  def down
    change_table(:project_external_sites, bulk: true) do |t|
      t.boolean(:use_constraints, default: false, null: false)
      t.integer(:import_limit, default: 10_000, null: false)
    end
    remove_column(:project_observations, :unreviewed)
    remove_column(:projects, :add_automatically)
  end
end
