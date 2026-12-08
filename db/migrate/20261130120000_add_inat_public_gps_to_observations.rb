# frozen_string_literal: true

# iNat's public point and positional accuracy for a reflection. For an
# obscured iNat observation they are the blurred values the public sees,
# while `lat`/`lng` may hold the private point, so placing a reflection
# in a Location must use these to stay no more precise than iNat.
# Existing reflections are filled from their iNat snapshot note by
# script/backfill_inat_public_gps_attributes.rb.
class AddInatPublicGpsToObservations < ActiveRecord::Migration[7.2]
  def change
    change_table(:observations, bulk: true) do |t|
      t.decimal(:inat_public_lat, precision: 15, scale: 10)
      t.decimal(:inat_public_lng, precision: 15, scale: 10)
      t.column(:inat_public_accuracy, :double)
    end
  end
end
