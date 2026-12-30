# frozen_string_literal: true

# Backs a suggestion's form on a Project's Participants tab: the
# strings to attach, the suggested Participant, and the name for a new
# one.
class FormObject::ParticipantAttach < FormObject::Base
  attribute :texts, default: -> { [] }
  attribute :candidate, :string
  attribute :name, :string

  def self.model_name
    ActiveModel::Name.new(self, nil, "Attach")
  end
end
