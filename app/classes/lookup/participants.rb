# frozen_string_literal: true

class Lookup::Participants < Lookup
  MODEL = Participant
  TITLE_METHOD = :name

  def initialize(vals, params = {})
    super
  end

  def lookup_method(name)
    Participant.name_has(name)
  end
end
