# frozen_string_literal: true

# A way a Participant's name has been written ("A. Karwowski",
# "Andrew Karwowsk"). A spelling belongs to one Participant, so a
# later read or import with the same text resolves to them.
class ParticipantSpelling < ApplicationRecord
  belongs_to :participant

  has_paper_trail(versions: { class_name: "ParticipantVersion" },
                  meta: { participant_id: :participant_id },
                  ignore: [:updated_at])

  validates :spelling, presence: true, length: { maximum: 255 },
                       uniqueness: { case_sensitive: false }

  before_validation { self.match_key = Participant::NameMatch.key(spelling) }

  def self.normalize(text)
    text.to_s.squish[0, 255]
  end

  def spelling=(text)
    super(self.class.normalize(text))
  end
end
