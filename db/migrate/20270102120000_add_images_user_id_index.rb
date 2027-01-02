# frozen_string_literal: true

# A reuse-pane pattern search scopes every query to the current user's
# images first -- the only other index on this table is `dhash`, so
# that scope was a full table scan.
class AddImagesUserIDIndex < ActiveRecord::Migration[7.2]
  def change
    add_index(:images, :user_id)
  end
end
