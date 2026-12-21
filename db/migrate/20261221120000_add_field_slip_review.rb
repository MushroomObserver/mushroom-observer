# frozen_string_literal: true

class AddFieldSlipReview < ActiveRecord::Migration[7.2]
  def change
    change_table(:field_slip_extracts, bulk: true) do |t|
      t.datetime(:reviewed_at)
      t.integer(:reviewed_by_id)
    end

    create_table(:field_slip_review_items) do |t|
      t.integer(:project_id, null: false)
      t.integer(:observation_id, null: false)
      t.integer(:image_id)
      t.string(:kind, null: false)
      t.string(:code, null: false)
      t.string(:reason, null: false)
      t.datetime(:settled_at)
      t.integer(:settled_by_id)
      t.timestamps
      t.index([:observation_id, :kind, :code], unique: true,
              name: "index_field_slip_review_items_on_problem")
      t.index([:project_id, :settled_at])
    end
  end
end
