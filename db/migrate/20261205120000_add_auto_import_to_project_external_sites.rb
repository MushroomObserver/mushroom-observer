# frozen_string_literal: true

# Enabling imports and importing automatically are separate choices
# (#5416). The first permits the arrangement and lets a project admin
# run an import by hand; this one is what the ten-minute cycle reads.
# Existing rows start with the cycle off, so a project joins it
# deliberately.
class AddAutoImportToProjectExternalSites < ActiveRecord::Migration[7.2]
  def change
    add_column(:project_external_sites, :auto_import, :boolean,
               default: false, null: false)
  end
end
