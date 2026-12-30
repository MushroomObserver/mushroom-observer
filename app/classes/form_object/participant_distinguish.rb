# frozen_string_literal: true

# Backs "different person" on a Project's Participants tab.
class FormObject::ParticipantDistinguish < FormObject::Base
  attribute :text, :string
  attribute :other, :string

  def self.model_name
    ActiveModel::Name.new(self, nil, "Distinguish")
  end
end
