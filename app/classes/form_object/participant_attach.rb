# frozen_string_literal: true

# Backs a cluster's form on a Project's collector review: the strings
# checked as one person, the suggested Participant, and the name for a
# new one.
class FormObject::ParticipantAttach < FormObject::Base
  attribute :texts, default: -> { [] }
  attribute :candidate, :string
  attribute :name, :string

  def self.model_name
    ActiveModel::Name.new(self, nil, "Attach")
  end
end
