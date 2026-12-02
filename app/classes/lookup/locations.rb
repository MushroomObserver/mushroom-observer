# frozen_string_literal: true

class Lookup::Locations < Lookup
  MODEL = Location
  TITLE_METHOD = :display_name

  def initialize(vals, params = {})
    super
  end

  def lookup_method(name)
    # Downcases and removes all punctuation, so it's a multi-string search
    # e.g. "sonoma co california usa"
    pattern = Location.clean_name(name.to_s).clean_pattern
    # Pick the shortest, most general name that matches everything.
    Location.shortest_names_with(pattern).limit(1)
  end

  # With `include_sub_locations: true`, expands each matched location
  # to itself plus every location whose name places it within that
  # location (name-hierarchy match, e.g. "Albion, California, USA" is
  # a sub-location of "California, USA").
  def lookup_ids
    ids = super
    return ids unless @params[:include_sub_locations]

    sub_location_ids(ids)
  end

  def sub_location_ids(ids)
    return ids if ids.blank?

    sub_ids = Location.where(id: ids).flat_map do |location|
      Location.sub_locations_of(location).ids
    end
    (ids + sub_ids).uniq
  end
end
