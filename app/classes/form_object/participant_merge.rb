# frozen_string_literal: true

# Backs the merge form: the Participant to merge into, by name,
# spelling or id, and the note the change log keeps.
class FormObject::ParticipantMerge < FormObject::Base
  attribute :into, :string
  attribute :note, :string

  def self.model_name
    ActiveModel::Name.new(self, nil, "Merge")
  end
end
