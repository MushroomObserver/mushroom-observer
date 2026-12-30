# frozen_string_literal: true

# Pairs of names a Project admin marked as different people, so the
# Participants tab stops suggesting them as one.
class CreateParticipantDistinctions < ActiveRecord::Migration[7.2]
  def change
    create_table(:participant_distinctions) do |t|
      t.string(:text_a, null: false)
      t.string(:text_b, null: false)
      t.integer(:user_id)
      t.timestamps
    end
    add_index(:participant_distinctions, [:text_a, :text_b],
              unique: true, name: "index_participant_distinctions_pair")
  end
end
