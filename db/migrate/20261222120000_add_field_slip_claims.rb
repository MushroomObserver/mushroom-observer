# frozen_string_literal: true

class AddFieldSlipClaims < ActiveRecord::Migration[7.2]
  def change
    create_table(:field_slip_claims) do |t|
      t.integer(:observation_id, null: false)
      t.integer(:user_id, null: false)
      t.datetime(:expires_at, null: false)
      t.timestamps
      t.index(:observation_id, unique: true)
    end
  end
end
