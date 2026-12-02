# frozen_string_literal: true

require("test_helper")

class Lookup::LocationsTest < UnitTestCase
  def test_ids_without_include_sub_locations
    california = locations(:california)

    assert_equal([california.id], Lookup::Locations.new(california).ids)
  end

  def test_ids_with_include_sub_locations
    california = locations(:california)
    albion = locations(:albion)

    ids = Lookup::Locations.new(california, include_sub_locations: true).ids

    assert_includes(ids, california.id)
    assert_includes(ids, albion.id)
  end

  def test_ids_with_include_sub_locations_no_sub_locations
    albion = locations(:albion)

    ids = Lookup::Locations.new(albion, include_sub_locations: true).ids

    assert_equal([albion.id], ids)
  end
end
