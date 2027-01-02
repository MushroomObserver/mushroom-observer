# frozen_string_literal: true

class CreateParticipants < ActiveRecord::Migration[7.2]
  def change
    create_participants
    create_participant_spellings
    create_observation_participants
    create_participant_versions
  end

  private

  def create_participants
    create_table(:participants) do |t|
      t.string(:name, null: false)
      t.integer(:user_id)
      t.string(:inat_username)
      t.boolean(:hidden, null: false, default: false)
      t.bigint(:merged_into_id)
      t.timestamps
      t.index(:name)
      t.index(:user_id, unique: true)
      t.index(:inat_username, unique: true)
    end
  end

  def create_participant_spellings
    create_table(:participant_spellings) do |t|
      t.bigint(:participant_id, null: false)
      t.string(:spelling, null: false)
      t.timestamps
      t.index(:spelling, unique: true)
      t.index(:participant_id)
    end
  end

  def create_observation_participants
    create_table(:observation_participants) do |t|
      t.integer(:observation_id, null: false)
      t.bigint(:participant_id, null: false)
      t.integer(:role, null: false)
      t.integer(:source, null: false)
      t.timestamps
      t.index([:observation_id, :participant_id, :role],
              unique: true, name: "index_obs_participants_unique")
      t.index([:participant_id, :role])
    end
  end

  # paper_trail's columns, plus the Participant every entry belongs
  # to, the note hiding/merging/splitting requires, and the links a
  # merge or split moved, which undo reads back.
  def create_participant_versions
    create_table(:participant_versions) do |t|
      t.string(:item_type, null: false)
      t.bigint(:item_id, null: false)
      t.string(:event, null: false)
      t.string(:whodunnit)
      t.text(:object, size: :long)
      t.text(:object_changes, size: :long)
      t.bigint(:participant_id)
      t.text(:note)
      t.text(:moved_links, size: :long)
      t.datetime(:created_at)
      t.index([:item_type, :item_id])
      t.index([:participant_id, :created_at])
    end
  end
end
