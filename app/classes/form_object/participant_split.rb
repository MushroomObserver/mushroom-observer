# frozen_string_literal: true

# Backs the split form: the new Participant's name, the spellings and
# Observations it takes, and the note the change log keeps.
class FormObject::ParticipantSplit < FormObject::Base
  attribute :name, :string
  attribute :note, :string
  attribute :spelling_ids, default: -> { [] }
  attribute :observation_ids, :string

  def self.model_name
    ActiveModel::Name.new(self, nil, "Split")
  end
end
