# frozen_string_literal: true

# Backs the hide/unhide form, whose note goes in the change log.
class FormObject::ParticipantVisibility < FormObject::Base
  attribute :note, :string

  def self.model_name
    ActiveModel::Name.new(self, nil, "Visibility")
  end

  # Submits as PATCH to the singular visibility resource.
  def persisted? = true
end
