# frozen_string_literal: true

class Query::Participants < Query
  query_attr(:created_at, [:time])
  query_attr(:updated_at, [:time])
  query_attr(:hidden, :boolean)
  query_attr(:name_has, :string)
  query_attr(:pattern, :string)

  def alphabetical_by
    @alphabetical_by ||= Participant[:name]
  end

  def self.default_order
    :name
  end
end
