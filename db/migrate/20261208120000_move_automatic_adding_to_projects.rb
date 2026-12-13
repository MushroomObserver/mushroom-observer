# frozen_string_literal: true

# Adding observations unattended becomes a project's setting rather
# than one external site's (#5853). A project with no external site
# adds its own candidates the same way, so the flag cannot live on
# `project_external_sites`, and project admins set it now.
#
# `project_observations.unreviewed` is the other half: a tuple is
# unreviewed when something automatic made it, so a coordinator can
# see what arrived without being asked. Everything already there was
# added by a person or by a field slip code, hence the false default.
#
# Three columns go. `use_constraints` off searched the sister
# iNaturalist project without narrowing by what the MO project is
# about, which is the flood this release guards against, and a project
# with no constraints searches the same either way -- so the search
# always follows the constraints now. `import_limit` is a flat 10,000
# in `Inat::Constants` instead of a per-row number, and `auto_import`
# moves to the new project column.
class MoveAutomaticAddingToProjects < ActiveRecord::Migration[7.2]
  # Minimal and model-free, per .claude/rules/dry_run_scripts.md: the
  # application models keep changing after a migration is written.
  class MigrationProject < ActiveRecord::Base
    self.table_name = "projects"
  end

  class MigrationProjectExternalSite < ActiveRecord::Base
    self.table_name = "project_external_sites"
  end

  def up
    add_column(:projects, :add_automatically, :boolean,
               default: false, null: false)
    add_column(:project_observations, :unreviewed, :boolean,
               default: false, null: false)
    carry_auto_import_to_projects
    change_table(:project_external_sites, bulk: true) do |t|
      t.remove(:use_constraints, :import_limit, :auto_import)
    end
  end

  def down
    change_table(:project_external_sites, bulk: true) do |t|
      t.boolean(:use_constraints, default: false, null: false)
      t.integer(:import_limit, default: 10_000, null: false)
      t.boolean(:auto_import, default: false, null: false)
    end
    carry_add_automatically_back
    remove_column(:project_observations, :unreviewed)
    remove_column(:projects, :add_automatically)
  end

  private

  def carry_auto_import_to_projects
    ids = MigrationProjectExternalSite.where(auto_import: true).
          distinct.pluck(:project_id)
    MigrationProject.where(id: ids).update_all(add_automatically: true)
  end

  # The search followed the constraints wherever adding was automatic,
  # so a rollback restores both flags together. `importing` comes with
  # them: the code this rolls back to validates that a row adding
  # unattended is a row importing, so restoring one without the other
  # leaves rows it refuses to save.
  def carry_add_automatically_back
    ids = MigrationProject.where(add_automatically: true).pluck(:id)
    MigrationProjectExternalSite.where(project_id: ids).
      update_all(auto_import: true, use_constraints: true,
                 importing: true)
  end
end
