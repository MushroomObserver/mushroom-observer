# frozen_string_literal: true

# A Participant's link to an Observation, with the role they played
# and where the link came from. Sources are ranked strongest first;
# a stronger source wins a disagreement within an Occurrence.
class ObservationParticipant < ApplicationRecord
  belongs_to :observation
  belongs_to :participant

  has_paper_trail(versions: { class_name: "ParticipantVersion" },
                  meta: { participant_id: :participant_id },
                  ignore: [:updated_at])

  enum :role, { collected: 1, identified: 2 }
  enum :source, { entered: 1, inat_field: 2, inat_login: 3,
                  owner_default: 4 }

  validates :participant_id, uniqueness: { scope: [:observation_id, :role] }

  # A lower rank is stronger.
  def self.source_rank(source)
    sources.fetch(source.to_s)
  end

  def stronger_than?(other)
    self.class.source_rank(source) < self.class.source_rank(other.source)
  end
end
