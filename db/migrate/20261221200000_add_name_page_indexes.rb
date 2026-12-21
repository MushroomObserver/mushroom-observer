# frozen_string_literal: true

# The Name page looks these up on every visit. Each scanned its whole
# table: every other index on namings starts with observation_id, and
# names had no index on either column.
class AddNamePageIndexes < ActiveRecord::Migration[7.2]
  def change
    add_index(:namings, :name_id)
    change_table(:names, bulk: true) do |t|
      t.index(:correct_spelling_id)
      t.index(:icn_id)
    end
  end
end
