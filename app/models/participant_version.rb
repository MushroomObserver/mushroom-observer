# frozen_string_literal: true

# One entry in a Participant's change log: field changes from
# paper_trail, plus the events it records by name (hide, unhide,
# merge, unmerge, split), the note those require, and the links a
# merge or split moved, which undo reads back.
class ParticipantVersion < ApplicationRecord
  include PaperTrail::VersionConcern

  self.table_name = "participant_versions"

  belongs_to :participant, optional: true

  serialize :moved_links, coder: JSON

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  def user
    User.safe_find(whodunnit.to_i) if whodunnit.present?
  end
end
