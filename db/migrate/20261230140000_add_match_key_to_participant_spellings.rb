# frozen_string_literal: true

# A spelling reduced to its letters, lowercased, so "keara_giannotti",
# "@Keara-Giannotti (iNat)" and "Keara Giannotti" find one another.
class AddMatchKeyToParticipantSpellings < ActiveRecord::Migration[7.2]
  def change
    add_column(:participant_spellings, :match_key, :string, null: false,
                                                            default: "")
    add_index(:participant_spellings, :match_key)
  end
end
