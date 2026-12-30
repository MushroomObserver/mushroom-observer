# frozen_string_literal: true

# Backs settling an Occurrence's collector conflict on a Project's
# Participants tab: the Occurrence, and the member whose collectors to
# keep (none means keep everyone named).
class FormObject::ParticipantResolve < FormObject::Base
  attribute :occurrence_id, :integer
  attribute :keep, :integer

  def self.model_name
    ActiveModel::Name.new(self, nil, "Resolve")
  end
end
