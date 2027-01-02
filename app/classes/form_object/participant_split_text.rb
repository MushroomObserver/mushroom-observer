# frozen_string_literal: true

# Backs splitting a string that names several people, on a Project's
# Participants tab.
class FormObject::ParticipantSplitText < FormObject::Base
  attribute :text, :string
  attribute :names, :string

  def self.model_name
    ActiveModel::Name.new(self, nil, "SplitText")
  end
end
