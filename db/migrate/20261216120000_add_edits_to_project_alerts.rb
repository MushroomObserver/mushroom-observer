# frozen_string_literal: true

# What changed on an observation besides its name: data fields filled
# in or changed, and the location moved, sharpened or hidden.
class AddEditsToProjectAlerts < ActiveRecord::Migration[7.2]
  def change
    add_column(:project_alerts, :edits, :text)
  end
end
