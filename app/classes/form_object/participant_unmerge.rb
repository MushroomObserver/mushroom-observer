# frozen_string_literal: true

# Backs the undo-merge form, whose note goes in the change log.
class FormObject::ParticipantUnmerge < FormObject::Base
  attribute :note, :string

  def self.model_name
    ActiveModel::Name.new(self, nil, "Unmerge")
  end
end
