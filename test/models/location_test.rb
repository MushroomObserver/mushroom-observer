# frozen_string_literal: true

require("test_helper")

class LocationTest < UnitTestCase
  include ActiveJob::TestHelper

  # See CacheStoreSelector -- the cache isn't rolled back with the DB.
  def teardown
    I18n.backend.backends.first.delete_translation(:es, :unknown_locations)
    super
  end

  def bad_location(str)
    assert_not_equal(Location.dubious_name?(str, true), [])
  end

  def good_location(str)
    assert_not(Location.dubious_name?(str))
  end

  # Locations are a shared resource; any logged-in user can edit.
  # (Only nil user is rejected.)
  def test_can_edit_allows_any_logged_in_user
    loc = locations(:burbank)
    assert(loc.can_edit?(rolf), "Creator should be able to edit")
    assert(loc.can_edit?(mary),
           "Non-creator logged-in user should be able to edit")
    assert_not(loc.can_edit?(nil), "Nil user should not be able to edit")
  end

  def test_dubious_name
    bad_location("Albion,California,  USA")
    bad_location("Albion, California")
    bad_location("USA, North America")
    bad_location("San Francisco, USA")
    bad_location("San Francisco, CA, USA")
    # bad_location("Tilden Park, California, USA") - can't detect
    # bad_location("Tilden Park, Kensington, California, USA") - can't detect
    bad_location("Albis Mountain Range, Zurich area, Switzerland")
    # bad_location("Southern California, California, USA") - can't detect
    bad_location("South California, USA")
    bad_location("Western Australia")
    bad_location("Mt Tam SP, Marin County, CA, USA.")
    bad_location("Washington, DC, USA")
    bad_location("bedford, new york, usa")
    bad_location("Hong Kong, China N22.498, E114.178")
    bad_location("Washington DC, USA in wood chips")
    bad_location("Washington DC, USA (near the mall)")
    bad_location("Montréal, Québec, Canada")
    bad_location("10th Ave. & Lincoln Way, San Francisco, CA USA")
    bad_location("Above (about 4800 ft) Chester, California, USA")
    good_location("Albion, California, USA")
    good_location("Unknown")
    good_location("Earth")
    good_location("North America")
    good_location("San Francisco, California, USA")
    good_location("San Francisco, San Francisco Co., California, USA")
    good_location("Tilden Park, Contra Costa Co., California, USA")
    good_location("Albis Mountain Range, near Zurich, Switzerland")
    good_location("Southern California, USA")
    good_location("Western Australia, Australia")
    good_location("Pemberton, Western Australia, Australia")
    good_location("Mount Tamalpais State Park, Marin Co., California, USA")
    good_location("Washington DC, USA")
    good_location("Bedford, New York, USA")
    good_location("Hong Kong, China")
    good_location("Washington DC, USA")
    good_location("The Mall, Washington DC, USA")
    good_location("Montreal, Quebec, Canada")
    good_location("10th Ave. and Lincoln Way, San Francisco, California, USA")
    good_location("near Chester, California, USA")
    good_location("Mexico")
    good_location("Mexico, Mexico")
    good_location("Guanajuato, Mexico")
  end

  def test_dubious_reasons_for_returns_empty_when_approved_matches
    # When `approved:` equals `place_name`, the dubious check is short-
    # circuited even for an obviously bad name.
    bad_name = "Albion, California" # missing country -- normally dubious
    reasons = Location.dubious_reasons_for(
      user: rolf, place_name: bad_name, approved: bad_name
    )
    assert_equal([], reasons)
  end

  def test_dubious_reasons_for_runs_check_when_approved_differs
    # When `approved:` does not match `place_name`, the dubious check
    # runs and returns the reasons.
    bad_name = "Albion, California"
    reasons = Location.dubious_reasons_for(
      user: rolf, place_name: bad_name, approved: "Something Else"
    )
    assert_not_empty(reasons)
  end

  def test_dubious_reasons_for_returns_empty_for_clean_name
    reasons = Location.dubious_reasons_for(
      user: rolf, place_name: "Albion, California, USA"
    )
    assert_equal([], reasons)
  end

  def test_dubious_reasons_for_normalizes_falsy_to_empty_array
    # Defensive: if `dubious_name?` ever returns a falsy value, the
    # helper still returns an array so callers can use `.empty?`
    # without nil-checks.
    Location.stub(:dubious_name?, nil) do
      reasons = Location.dubious_reasons_for(
        user: rolf, place_name: "Anywhere"
      )
      assert_equal([], reasons)
    end
  end

  def test_understood_country
    assert(Location.understood_country?("USA"))
    assert(Location.understood_country?("Afghanistan"))
    assert_not(Location.understood_country?("Moon"))
  end

  def test_understood_continent
    assert(Location.understood_continent?("Central America"))
    assert_not(Location.understood_continent?("Atlantis"))
    assert(Location.countries_in_continent("Europe").include?("France"))
    assert_not(Location.countries_in_continent("Europe").include?("Canada"))
  end

  def test_understood_continents
    assert_equal(Location::UNDERSTOOD_CONTINENTS,
                 Location.understood_continents)
  end

  def test_understood_states
    assert_equal(Location::UNDERSTOOD_STATES["USA"],
                 Location.understood_states("USA"))
  end

  def test_title_display_name
    loc = locations(:albion)
    assert_equal(loc.name.split(", ").first, loc.title_display_name)
  end

  def test_textile_name
    loc = locations(:albion)
    assert_equal(loc.display_name, loc.textile_name)
  end

  def test_clean_name_leave_stars
    assert_equal("albion california us*a",
                 Location.clean_name("Albion, California, US*A!", true))
  end

  def test_validate_user_missing
    loc = Location.new(
      name: "Nowhere, USA", scientific_name: "USA, Nowhere",
      north: 10, south: 0, east: 10, west: 0
    )
    assert_not(loc.valid?)
    assert_not_empty(loc.errors[:user])
  end

  def test_versioning
    loc = Location.create!(
      name: "Anywhere",
      scientific_name: "Anywhere",
      north: 60,
      south: 50,
      east: 40,
      west: 30
    ) { |l| l.current_user = mary }
    assert_equal(mary.id, loc.user_id)
    assert_equal(mary.id, loc.versions.last.user_id)
    # Make sure the box_area was calculated correctly
    assert_equal(loc.box_area.round(6), loc.calculate_area.round(6))
    # Make sure the center_lat and center_lng were calculated correctly
    center_lat, center_lng = loc.center
    assert_equal(loc.center_lat, center_lat)
    assert_equal(loc.center_lng, center_lng)

    loc.current_user = rolf
    loc.display_name = "Anywhere, USA"
    loc.save
    assert_equal(mary.id, loc.user_id)
    assert_equal(rolf.id, loc.versions.last.user_id)
    assert_equal(mary.id, loc.versions.first.user_id)

    desc = LocationDescription.create!(
      location: loc,
      notes: "Something."
    ) { |d| d.current_user = dick }
    assert_equal(dick.id, desc.user_id)
    assert_equal(dick.id, desc.versions.last.user_id)
    assert_equal(mary.id, loc.user_id)
    assert_equal(rolf.id, loc.versions.last.user_id)
    assert_equal(mary.id, loc.versions.first.user_id)

    desc.current_user = rolf
    desc.notes = "Something else."
    desc.save
    assert_equal(dick.id, desc.user_id)
    assert_equal(rolf.id, desc.versions.last.user_id)
    assert_equal(dick.id, desc.versions.first.user_id)
  end

  def test_derives_scientific_name_from_name
    loc = Location.new(
      name: "Albion, California, USA",
      north: 60, south: 50, east: 40, west: 30, user: rolf
    )
    loc.valid?
    assert_equal("USA, California, Albion", loc.scientific_name)
  end

  def test_derives_name_from_scientific_name
    loc = Location.new(
      scientific_name: "USA, California, Albion",
      north: 60, south: 50, east: 40, west: 30, user: rolf
    )
    loc.valid?
    assert_equal("Albion, California, USA", loc.name)
  end

  def test_does_not_override_explicit_name_or_scientific_name
    loc = Location.new(
      name: "Albion, California, USA",
      scientific_name: "Somewhere Else",
      north: 60, south: 50, east: 40, west: 30, user: rolf
    )
    loc.valid?
    assert_equal("Somewhere Else", loc.scientific_name)
  end

  def test_validate_name_missing
    loc = Location.new(
      north: 60, south: 50, east: 40, west: 30, user: rolf
    )
    assert_not(loc.valid?)
    assert_not_empty(loc.errors[:name])
    assert_not_empty(loc.errors[:scientific_name])
  end

  def test_validate_name_too_long
    loc = Location.new(
      name: "Albion, California, USA" * 100,
      north: 60, south: 50, east: 40, west: 30, user: rolf
    )
    assert_not(loc.valid?)
    assert_not_empty(loc.errors[:name])
  end

  def test_validate_scientific_name_too_long
    loc = Location.new(
      scientific_name: "USA, California, Albion" * 100,
      north: 60, south: 50, east: 40, west: 30, user: rolf
    )
    assert_not(loc.valid?)
    assert_not_empty(loc.errors[:scientific_name])
  end

  # Method should populate location box_area, center_lat, center_lng
  # and observation location_lat location_lng columns
  def test_update_box_area_and_center_columns
    Location.update_box_area_and_center_columns

    # this Location does not have area or center already set in fixtures
    not_set = locations(:sortable_observation_user_location)
    assert_equal(not_set.center_lat, not_set.calculate_lat,
                 "Location #{not_set.name} should have had center_lat " \
                 "calculated by update_box_area_and_center_columns")
    not_set.observations.find_each do |obs|
      assert_equal(obs.location_lat, not_set.center_lat,
                   "Observation #{obs.name} should have had location_lat " \
                   "copied from #{not_set.name}")
    end
    # Location area / center are in fixtures, but center not set in obs fixtures
    locs = [locations(:burbank), locations(:albion)]
    locs.each do |loc|
      loc.observations.find_each do |obs|
        assert_equal(obs.location_lat, loc.center_lat,
                     "Observation #{obs.name} should have had location_lat " \
                     "copied from #{loc.name}")
      end
    end
    big = locations(:california)
    big.observations.each do |obs|
      assert_nil(obs.location_lat,
                 "Observation #{obs.name} should have had location_lat " \
                 "nil because #{big.name} is too large")
    end
    # Test updating a location box, that the center and area are recalculated
    # and propagated to associated observations
    rey = locations(:point_reyes)
    rey_area = rey.calculate_area.round(4)
    new_bounds = rey.bounding_box.merge(north: 38.2461)
    box = Mappable::Box.new(**new_bounds)
    box_area = box.calculate_area.round(4)
    assert_not_equal(rey_area, box_area)

    rey.update!(**new_bounds)
    assert_equal(rey.center_lat, box.calculate_lat)
    assert_equal(rey.box_area.round(4), box_area)
    rey.observations.each do |obs|
      assert_equal(obs.location_lat, rey.center_lat,
                   "Observation #{obs.name} should have had location_lat " \
                   "copied from #{rey.name}")
    end
  end

  # --------------------------------------
  #  Test email notification heuristics.
  # --------------------------------------

  # Tests for location change email notifications migrated to deliver_later.
  # Uses assert_enqueued_with to verify correct recipients.
  def test_email_notification
    loc  = locations(:albion)
    desc = location_descriptions(:albion_desc)

    location_version = loc.version
    description_version = desc.version

    desc.authors.clear
    desc.editors.clear
    desc.reload

    rolf.email_locations_admin  = false
    rolf.email_locations_author = true
    rolf.email_locations_editor = false
    rolf.save

    mary.email_locations_admin  = false
    mary.email_locations_author = true
    mary.email_locations_editor = false
    mary.save

    dick.email_locations_admin  = false
    dick.email_locations_author = true
    dick.email_locations_editor = false
    dick.save

    assert_equal(0, desc.authors.length)
    assert_equal(0, desc.editors.length)

    # email types:  author  editor  interest
    # 1 Rolf:       x       .       .
    # 2 Mary:       x       .       .
    # 3 Dick:       x       .       .
    # Authors: --   editors: --
    # Rolf changes notes: no emails (no authors yet); Rolf becomes editor.
    desc.reload
    desc.current_user = rolf
    assert_no_enqueued_jobs do
      desc.notes = ""
      desc.save
    end
    assert_equal(description_version + 1, desc.version)
    assert_equal(0, desc.authors.length)
    assert_equal(1, desc.editors.length)
    assert_equal(rolf, desc.editors.first)

    # email types:  author  editor  interest
    # 1 Rolf:       x       .       .
    # 2 Mary:       x       .       .
    # 3 Dick:       x       .       .
    # Authors: --   editors: Rolf
    # Mary writes notes: no emails; Mary becomes author.
    desc.reload
    desc.current_user = mary
    assert_no_enqueued_jobs do
      desc.notes = "Mary wrote this."
      desc.save
    end
    assert_equal(description_version + 2, desc.version)
    assert_equal(1, desc.authors.length)
    assert_equal(1, desc.editors.length)
    assert_equal(mary, desc.authors.first)
    assert_equal(rolf, desc.editors.first)

    # email types:  author  editor  interest
    # 1 Rolf:       x       .       .
    # 2 Mary:       x       .       .
    # 3 Dick:       x       .       .
    # Authors: Mary   editors: Rolf
    # Now when Rolf changes the notes Mary should get notified.
    desc.reload
    desc.current_user = rolf
    assert_enqueued_with(
      job: ActionMailer::MailDeliveryJob,
      args: lambda { |args|
        mailer_args = args[3][:args].first
        args[0] == "LocationChangeMailer" &&
          mailer_args[:sender] == rolf &&
          mailer_args[:receiver] == mary &&
          mailer_args[:location] == loc &&
          mailer_args[:description] == desc &&
          mailer_args[:old_loc_ver] == loc.version &&
          mailer_args[:new_loc_ver] == loc.version &&
          mailer_args[:old_desc_ver] == description_version + 2 &&
          mailer_args[:new_desc_ver] == description_version + 3
      }
    ) do
      desc.notes = "Rolf changed it to this."
      desc.save
    end
    assert_equal(1, desc.authors.length)
    assert_equal(1, desc.editors.length)
    assert_equal(mary, desc.authors.first)
    assert_equal(rolf, desc.editors.first)
    assert_equal(description_version + 3, desc.version)

    # Have Mary opt out of author-notifications to make sure that's why she
    # got the last email.
    mary.email_locations_author = false
    mary.save

    # email types:  author  editor  interest
    # 1 Rolf:       x       .       .
    # 2 Mary:       .       .       .
    # 3 Dick:       x       .       .
    # Authors: Mary   editors: Rolf
    # Have Dick change it to make sure rolf doesn't get an email as he is just
    # an editor and he has opted out of such notifications.
    desc.reload
    desc.current_user = dick
    assert_no_enqueued_jobs do
      desc.notes = "Dick changed it now."
      desc.save
    end
    assert_equal(description_version + 4, desc.version)
    assert_equal(1, desc.authors.length)
    assert_equal(2, desc.editors.length)
    assert_equal(mary, desc.authors.first)
    assert_equal([rolf.id, dick.id].sort, desc.editors.map(&:id).sort)

    # Have everyone request editor-notifications and have Dick change it again.
    # Only Rolf should get notified since Mary is an author, not an editor, and
    # Dick shouldn't send himself notifications.
    mary.email_locations_editor = true
    mary.save
    rolf.email_locations_editor = true
    rolf.save
    dick.email_locations_editor = true
    dick.save

    # email types:  author  editor  interest
    # 1 Rolf:       x       x       .
    # 2 Mary:       .       x       .
    # 3 Dick:       x       x       .
    # Authors: Mary   editors: Rolf, Dick
    desc.reload
    desc.current_user = dick
    assert_enqueued_with(
      job: ActionMailer::MailDeliveryJob,
      args: lambda { |args|
        mailer_args = args[3][:args].first
        args[0] == "LocationChangeMailer" &&
          mailer_args[:sender] == dick &&
          mailer_args[:receiver] == rolf &&
          mailer_args[:location] == loc &&
          mailer_args[:description] == desc &&
          mailer_args[:old_loc_ver] == loc.version &&
          mailer_args[:new_loc_ver] == loc.version &&
          mailer_args[:old_desc_ver] == description_version + 4 &&
          mailer_args[:new_desc_ver] == description_version + 5
      }
    ) do
      desc.notes = "Dick changed it again."
      desc.save
    end
    assert_equal(description_version + 5, desc.version)
    assert_equal(1, desc.authors.length)
    assert_equal(2, desc.editors.length)
    assert_equal(mary, desc.authors.first)
    assert_user_arrays_equal([rolf, dick], desc.editors)

    # Have Mary and Dick express interest, Rolf express disinterest,
    # then have Dick change it again.  Mary should get an email.
    Interest.create(target: loc, user: rolf, state: false)
    Interest.create(target: loc, user: mary, state: true)
    Interest.create(target: loc, user: dick, state: true)

    # email types:  author  editor  interest
    # 1 Rolf:       x       x       no
    # 2 Mary:       .       x       yes
    # 3 Dick:       x       x       yes
    # Authors: Mary   editors: Rolf, Dick
    loc.reload
    loc.current_user = dick
    assert_enqueued_with(
      job: ActionMailer::MailDeliveryJob,
      args: lambda { |args|
        mailer_args = args[3][:args].first
        args[0] == "LocationChangeMailer" &&
          mailer_args[:sender] == dick &&
          mailer_args[:receiver] == mary &&
          mailer_args[:location] == loc &&
          mailer_args[:description] == desc &&
          mailer_args[:old_loc_ver] == location_version &&
          mailer_args[:new_loc_ver] == location_version + 1 &&
          mailer_args[:old_desc_ver] == desc.version &&
          mailer_args[:new_desc_ver] == desc.version
      }
    ) do
      loc.display_name = "Another Name"
      loc.save
    end
    assert_equal(location_version + 1, loc.version)
    assert_equal(description_version + 5, desc.version)
    assert_equal(1, desc.authors.length)
    assert_equal(2, desc.editors.length)
    assert_equal(mary, desc.authors.first)
    assert_user_arrays_equal([rolf, dick], desc.editors)
  end

  def test_parse_latitude
    assert_nil(Location.parse_latitude(""))
    assert_in_delta(12.3456, Location.parse_latitude("12.3456"))
    assert_in_delta(-12.3456, Location.parse_latitude(" -12.3456 "))
    assert_nil(Location.parse_latitude("123.456"))
    assert_in_delta(12.3456, Location.parse_latitude("12.3456N"))
    assert_nil(Location.parse_latitude("12.3456E"))
    assert_in_delta(12.5824, Location.parse_latitude('12°34\'56.789"N'))
    assert_in_delta(12.5760, Location.parse_latitude("12 34.56"))
    assert_in_delta(-12.5760, Location.parse_latitude("-12 34 33.6"))
    assert_in_delta(-12.5822,
                    Location.parse_latitude(" 12 deg 34 min 56 sec S "))
    assert_in_delta(46.2345, Location.parse_latitude("46,234491"), 0.00001,
                    "Comma between digits should be a decimal point")
    assert_in_delta(46.2333, Location.parse_latitude("46, 14"), 0.00001,
                    "Comma and space should still separate degrees and minutes")
  end

  def test_parse_longitude
    assert_nil(Location.parse_longitude(""))
    assert_in_delta(12.3456, Location.parse_longitude("12.3456"))
    assert_in_delta(-12.3456, Location.parse_longitude(" -12.3456 "))
    assert_nil(Location.parse_longitude("190.456"))
    assert_in_delta(170.4560, Location.parse_longitude("170.456"))
    assert_in_delta(12.3456, Location.parse_longitude("12.3456E"))
    assert_nil(Location.parse_longitude("12.3456S"))
    assert_in_delta(12.5824, Location.parse_longitude('12°34\'56.789"E'))
    assert_in_delta(12.5760, Location.parse_longitude("12 34.56"))
    assert_in_delta(-12.5760, Location.parse_longitude("-12 34 33.6"))
    assert_in_delta(-12.5822, Location.parse_longitude(" 12deg 34min 56sec W "))
    assert_in_delta(-13.3301, Location.parse_longitude("-13,33007"), 0.00001,
                    "Comma between digits should be a decimal point")
  end

  def test_convert_altitude
    assert_nil(Location.parse_altitude(""))
    assert_nil(Location.parse_altitude("blah"))
    assert_equal(123, Location.parse_altitude("123"))
    assert_equal(-123, Location.parse_altitude("-123.456"))
    assert_equal(-124, Location.parse_altitude("-123.567"))
    assert_equal(123, Location.parse_altitude("123m"))
    assert_equal(123, Location.parse_altitude(" 123 m. "))
    assert_equal(37, Location.parse_altitude("123ft"))
    assert_equal(38, Location.parse_altitude("124'"))
    assert_equal(1235, Location.parse_altitude("1234,5 m"),
                 "Comma between digits should be a decimal point")
  end

  def test_decimal_comma_box
    loc = locations(:albion)
    loc.north = "46,5"
    loc.south = "46,2"
    loc.east = "13,5"
    loc.west = "13,2"
    loc.high = "1500,4"
    loc.low = "1200,6"

    assert_equal([46.5, 46.2, 13.5, 13.2],
                 [loc.north, loc.south, loc.east, loc.west].map(&:to_f),
                 "Commas in the box should be decimal points")
    assert_equal([1500.4, 1200.6], [loc.high, loc.low],
                 "Commas in elevation should be decimal points")
    assert(loc.valid?, "Box with decimal commas should be valid")
  end

  def test_box_keeps_precision
    loc = locations(:albion)
    north = loc.north + 0.00001
    loc.north = north
    loc.south = "12,3456789"

    assert_equal(north, loc.north,
                 "A number assigned from code should not be rounded")
    assert_equal(BigDecimal("12.3456789"), loc.south,
                 "A typed decimal should not be rounded")
  end

  def test_unparseable_box_fails_validation
    loc = locations(:albion)
    loc.north = "46;5"
    loc.low = "abc"

    assert_not(loc.valid?,
               "Unparseable box values should not save as their leading number")
    assert_not_empty(loc.errors[:north], "North should have an error")
    assert_not_empty(loc.errors[:low], "Low should have an error")
  end

  def test_unknown
    loc = locations(:unknown_location)
    assert_objs_equal(loc, Location.unknown)
    assert(Location.names_for_unknown.include?("Unknown"))
    assert(Location.names_for_unknown.include?("Earth"))
    assert_true(Location.is_unknown?("Unknown"))
    assert_true(Location.is_unknown?("Earth"))
    assert_true(Location.is_unknown?("World"))
    assert_true(Location.is_unknown?("Anywhere"))
  end

  # official_unknown always reads the English word list from i18n,
  # regardless of the viewer's current locale -- it's a fixed :en
  # lookup (see Location.official_unknown), not derived from
  # I18n.locale like :unknown_locations.l is.
  def test_official_unknown_is_locale_independent
    english_words = Location.official_unknown
    assert_includes(english_words, "Unknown")
    assert_includes(english_words, "Earth")

    I18n.with_locale(:es) do
      assert_equal(english_words, Location.official_unknown)
    end
  end

  def test_unknown2
    loc1 = locations(:unknown_location)
    loc2 = Location.unknown
    assert_objs_equal(loc1, loc2)
    I18n.with_locale(:es) do
      loc3 = Location.unknown
      assert_objs_equal(loc1, loc3)
      TranslationString.store_localizations(
        :es, { unknown_locations: "Desconocido" }
      )
      loc4 = Location.unknown
      assert_objs_equal(loc1, loc4)
    end
  end

  def test_merge_with_user
    do_merge_test(rolf)
  end

  def test_merge_with_species_lists
    do_merge_test(SpeciesList.first)
  end

  def test_merge_with_observation
    do_merge_test(Observation.last)
  end

  def do_merge_test(obj)
    loc1 = locations(:albion)
    loc2 = locations(:nybg_location)
    obj.update_attribute(:location, loc1)
    obj.reload
    assert_equal(loc1.id, obj.location_id)
    loc2.merge(rolf, loc1)
    obj.reload
    assert_equal(loc2.id, obj.location_id)
  end

  def test_change_scientific_name
    loc = Location.first

    loc.current_user = rolf
    assert_equal("postal", rolf.location_format)
    loc.update_attribute(:display_name, "One, Two, Three")
    assert_equal("One, Two, Three", loc.name)
    assert_equal("Three, Two, One", loc.scientific_name)

    loc.current_user = roy
    assert_equal("scientific", roy.location_format)
    loc.update_attribute(:display_name, "Un, Deux, Trois")
    assert_equal("Trois, Deux, Un", loc.name)
    assert_equal("Un, Deux, Trois", loc.scientific_name)
  end

  def test_force_valid_lat_lngs
    loc = locations(:albion)

    # Make sure a good location is unchanged.
    loc.north = 8
    loc.south = 6
    loc.east = 4
    loc.west = 2
    loc.force_valid_lat_lngs!
    assert_equal([8, 6, 4, 2], [loc.north, loc.south, loc.east, loc.west])

    # Make sure north/south reversed is fixed.
    loc.north = -8
    loc.south = 6
    loc.east = 4
    loc.west = 2
    loc.force_valid_lat_lngs!
    assert_equal([-0.9999, -1.0001, 3.0001, 2.9999],
                 [loc.north, loc.south, loc.east, loc.west])

    # Make sure point is expanded to tiny box.
    loc.north = 6
    loc.south = 6
    loc.east = 4
    loc.west = 4
    loc.force_valid_lat_lngs!
    assert_equal([6.0001, 5.9999, 4.0001, 3.9999],
                 [loc.north, loc.south, loc.east, loc.west])

    # Make sure good box spanning dateline is unchanged.
    loc.north = 8
    loc.south = 6
    loc.east = -170
    loc.west = 170
    loc.force_valid_lat_lngs!
    assert_equal([8, 6, -170, 170], [loc.north, loc.south, loc.east, loc.west])
  end

  def test_destroy_orphans_log
    loc = locations(:mitrula_marsh)
    log = loc.rss_log
    assert_not_nil(log)
    loc.destroy!
    assert_nil(log.reload.target_id)
  end

  def test_merge_orphans_log
    loc1 = locations(:mitrula_marsh)
    loc2 = locations(:albion)
    log1 = loc1.rss_log
    log2 = loc2.rss_log
    assert_not_nil(log1)
    assert_not_nil(log2)
    loc2.merge(rolf, loc1)
    assert_nil(log1.reload.target_id)
    assert_not_nil(log2.reload.target_id)
    assert_equal(:log_orphan, log1.parse_log[0][0])
    assert_equal(:log_location_merged, log1.parse_log[1][0])
  end

  def test_merge_combines_non_conflicting_public_descriptions
    loc1 = new_location_for_merge("Merge Source")
    loc2 = new_location_for_merge("Merge Dest")
    desc1 = LocationDescription.create!(
      location: loc1, user: rolf, source_type: :public,
      gen_desc: "General from source"
    )
    desc1.add_author(mary)
    desc1.add_editor(katrina)
    desc2 = LocationDescription.create!(
      location: loc2, user: rolf, source_type: :public,
      ecology: "Ecology from dest"
    )
    loc1.update!(description: desc1)
    loc2.update!(description: desc2)

    loc2.merge(rolf, loc1)

    desc2.reload
    assert_equal("General from source", desc2.gen_desc)
    assert_equal("Ecology from dest", desc2.ecology)
    assert_includes(desc2.authors, mary)
    assert_includes(desc2.editors, katrina)
    assert_not(LocationDescription.exists?(desc1.id))
  end

  def test_merge_leaves_conflicting_public_descriptions_unmerged
    loc1 = new_location_for_merge("Merge Source")
    loc2 = new_location_for_merge("Merge Dest")
    desc1 = LocationDescription.create!(
      location: loc1, user: rolf, source_type: :public,
      gen_desc: "Source version"
    )
    desc2 = LocationDescription.create!(
      location: loc2, user: rolf, source_type: :public,
      gen_desc: "Dest version"
    )
    loc1.update!(description: desc1)
    loc2.update!(description: desc2)

    loc2.merge(rolf, loc1)

    desc2.reload
    assert_equal("Dest version", desc2.gen_desc)
    assert(LocationDescription.exists?(desc1.id))
    assert_equal(loc2.id, LocationDescription.find(desc1.id).location_id)
  end

  def new_location_for_merge(prefix)
    Location.create!(
      name: "#{prefix}, USA", scientific_name: "USA, #{prefix}",
      north: 10, south: 0, east: 10, west: 0, user: rolf
    )
  end

  # test BoxMethods module `lat_lng_close?` method
  def test_lat_lng_close
    loc = locations(:east_lt_west_location)
    # The centrum of the location is provided by BoxMethods#center, lat, lng
    assert_true(loc.lat_lng_close?(loc.calculate_lat, loc.calculate_lng),
                "Location's centrum should be 'close' to Location.")
    assert_false(loc.lat_lng_close?(loc.calculate_lat, loc.calculate_lng + 180),
                 "Opposite side of globe should not be 'close' to Location.")
  end

  # BoxMethods#km_from_point on a box that straddles the antimeridian
  # exercises the dateline branch of `lng_inside?`: a point is inside
  # when it's either >= west (east hemisphere side of the wrap) or
  # <= east (west hemisphere side). Both "inside" cases must return
  # zero distance; points outside the wrap must return positive km.
  def test_km_from_point_on_dateline_wrapping_box
    loc = locations(:east_lt_west_location)
    lat = (loc.north + loc.south) / 2.0

    assert_in_delta(
      0, loc.km_from_point(lat, loc.west + 0.1), 1e-6,
      "A point east of `west` on a wrapping box is inside the box."
    )
    assert_in_delta(
      0, loc.km_from_point(lat, loc.east - 0.1), 1e-6,
      "A point west of `east` on a wrapping box is inside the box."
    )

    # Antipodal longitude (roughly 0° here) is in the non-wrapped gap
    # between east and west, so it should be clearly outside.
    assert_operator(loc.km_from_point(lat, 0.0), :>, 0,
                    "A point in the non-wrapped longitude gap is " \
                    "outside the box.")
  end

  # ----------------------------------------------------
  #  Scopes
  #    Explicit tests of some scopes to improve coverage
  # ----------------------------------------------------

  def test_scope_name_has
    assert_includes(
      Location.name_has("Albion"),
      locations(:albion)
    )
    assert_empty(Location.name_has(ARBITRARY_SHA))
  end

  def test_scope_one_region
    assert_includes(
      Location.one_region("New York, USA"),
      locations(:nybg_location)
    )
    assert_not_includes(
      Location.one_region("York"),
      locations(:nybg_location),
      "Entire trailing part of Location name should match region"
    )
    assert_empty(Location.one_region(ARBITRARY_SHA))
  end

  def test_scope_region
    expects = Location.region(["California, USA", "New York, USA"]).
              reorder(id: :asc)
    assert_includes(expects, locations(:nybg_location))
    assert_includes(expects, albion)
    assert_includes(expects, california)
    assert_not_includes(expects, wrangel)
    assert_not_includes(expects, perkatkun)
  end

  def test_contains_edges
    loc = albion
    assert(loc.contains_lat?(loc.north), "Location should contain its N edge")
    assert(loc.contains_lat?(loc.south), "Location should contain its S edge")
    assert(loc.contains_lng?(loc.west), "Location should contain its W edge")
    assert(loc.contains_lng?(loc.east), "Location should contain its E edge")
  end

  def test_scope_contains_point
    [
      locations(:albion),
      locations(:perkatkun),
      locations(:east_lt_west_location)
    ].each { |loc| contains_corners(loc) }
  end

  def contains_corners(loc)
    assert(Location.contains_point(lat: loc.north, lng: loc.east).
      include?(loc), "#{loc.name} should contain its NE corner")
    assert(Location.contains_point(lat: loc.south, lng: loc.west).
      include?(loc), "#{loc.name} should contain its SW corner")
  end

  # Regression (issue #5080): a straddling box's containment check used
  # to be AND-based instead of OR-based, which happened to still pass
  # the exact-corner assertions above (the buggy clause coincides with
  # the correct answer right at the boundary) but matched points nowhere
  # near the location everywhere else -- e.g. (0, 0) "contained" by
  # Kiribati. east_lt_west_location (Wrangel Island, west=178.648,
  # east=-177.433) straddles 180 with a narrow gap; (0, 0) is on the
  # opposite side of the globe from it.
  def test_scope_contains_point_excludes_points_outside_straddling_box
    loc = locations(:east_lt_west_location)
    # Same latitude as the box (so only the longitude logic is under
    # test), but a longitude on the opposite side of the globe from
    # its narrow straddling gap (west=178.648 to east=-177.433).
    lat = (loc.north + loc.south) / 2

    assert_not(Location.contains_point(lat:, lng: 0).include?(loc),
               "#{loc.name} should not contain a point on the far side " \
               "of the globe from its straddling box")
  end

  def cal
    locations(:california)
  end

  def missing_west_box
    { north: cal.north, south: cal.south, east: cal.east }
  end

  def outa_bounds_box
    { north: 91, south: cal.south, east: cal.east, west: cal.west }
  end

  def north_southerthan_south_box
    { north: cal.south - 10, south: cal.south, east: cal.east, west: cal.west }
  end

  def test_scope_sub_locations_of
    california = locations(:california)
    subs = Location.sub_locations_of(california)

    # Albion, Burbank, etc. end with ", California, USA"
    assert_includes(subs, locations(:albion))
    assert_includes(subs, locations(:burbank))
    # California itself is excluded
    assert_not_includes(subs, california)
    # Unrelated locations excluded
    assert_not_includes(subs, locations(:nybg_location))
  end

  # supplements API tests
  def test_scope_in_box
    cal = locations(:california)
    locs_in_cal_box = Location.in_box(**cal.bounding_box)
    assert_includes(locs_in_cal_box, locations(:albion))
    assert_includes(locs_in_cal_box, cal)

    wrangel = locations(:east_lt_west_location)
    locs_in_wrangel_box = Location.in_box(**wrangel.bounding_box)
    assert_includes(locs_in_wrangel_box, wrangel)
    assert_not_includes(locs_in_wrangel_box, cal)

    assert_empty(
      Location.in_box(**missing_west_box),
      "`scope: in_box` should be empty if an argument is missing"
    )
    assert_empty(
      Location.in_box(**outa_bounds_box),
      "`scope: in_box` should be empty if an argument is out of bounds"
    )
    assert_empty(
      Location.in_box(**north_southerthan_south_box),
      "`scope: in_box` should be empty if N < S"
    )
  end

  # Regression test: searching with a location's own bounding box (rounded to
  # 4 decimal places as in form inputs) should return that location.
  def test_scope_in_box_finds_location_with_rounded_coordinates
    salt_point = locations(:salt_point)

    # Simulate form input rounding (4 decimal places)
    rounded_box = {
      north: salt_point.north.round(4),
      south: salt_point.south.round(4),
      east: salt_point.east.round(4),
      west: salt_point.west.round(4)
    }

    results = Location.in_box(**rounded_box)
    assert_includes(results, salt_point,
                    "in_box should find location when searched with its own " \
                    "rounded bounding box coordinates")
  end

  def test_scope_contains_box
    # loc doesn't straddle 180
    #   potential br (bounding rectangle, external_loc) to "left" of loc
    do_contains_box(loc: albion, external_loc: perkatkun,
                    regions: [california, earth])

    #   potential br overlaps only "left" side of loc
    overlaps_albion_west =
      Location.create(
        name: "overlaps_albion_west", scientific_name: "overlaps_albion_west",
        user: users(:rolf),
        north: albion.north, south: albion.south, east: albion.east - 0.05,
        west: albion.west - 0.05
      )
    do_contains_box(loc: albion, external_loc: overlaps_albion_west)

    #   potential br overlaps only "right" side of loc
    overlaps_albion_east =
      Location.create(
        name: "overlaps_albion_east", scientific_name: "overlaps_albion_east",
        user: users(:rolf),
        north: albion.north, south: albion.south, west: albion.west + 0.05,
        east: albion.east + 0.05
      )
    do_contains_box(loc: albion, external_loc: overlaps_albion_east)

    #   potential br (bounding rectangle) entirely to "right" of loc
    nybg = locations(:nybg_location)
    do_contains_box(loc: albion, external_loc: nybg)

    # loc straddles 180
    #   potential br entirely outside of loc
    russia = Location.create(
      name: "russia", scientific_name: "russia", user: users(:rolf),
      north: 86.217, south: 38.083, west: 27.370116, east: -168.995128
    )
    do_contains_box(loc: wrangel, external_loc: albion,
                    regions: [russia, earth])
    #   potential br overlaps only "left" side of loc
    overlaps_wrangel_west =
      Location.create(
        name: "overlaps_wrangel_west",
        scientific_name: "overlaps_wrangel_west",
        user: users(:rolf),
        north: wrangel.north, south: wrangel.south, east: wrangel.east - 0.05,
        west: wrangel.west - 0.05
      )
    do_contains_box(loc: wrangel, external_loc: overlaps_wrangel_west)

    #   potential br overlaps only "right" side of loc
    overlaps_wrangel_east =
      Location.create(
        name: "overlaps_wrangel_east",
        scientific_name: "overlaps_wrangel_east",
        user: users(:rolf),
        north: wrangel.north, south: wrangel.south, east: wrangel.east + 0.05,
        west: wrangel.west + 0.05
      )
    do_contains_box(loc: wrangel, external_loc: overlaps_wrangel_east)

    # These failed depending on the rounding correction used by `contains_box`
    do_contains_box(loc: perkatkun, regions: [wrangel, earth])
    do_contains_box(loc: california, regions: [earth])
  end

  def test_scope_with_minimum_bounding_box_containing_point
    falmouth = locations(:falmouth)
    assert_equal(
      falmouth,
      Location.with_minimum_bounding_box_containing_point(
        lat: falmouth.center_lat, lng: falmouth.center_lng
      )
    )

    california_locations = Location.where(Location[:name] =~ /California, USA$/)
    assert_empty(
      california_locations.with_minimum_bounding_box_containing_point(
        lat: falmouth.center_lat, lng: falmouth.center_lng
      )
    )
  end

  def test_shrinking_box_relocates_observation_outside_it
    outer, inner = create_nested_locations
    leaving = place_obs(:minimal_unknown_obs, inner, -55.5, 105.5)
    staying = place_obs(:detailed_unknown_obs, inner, -54.5, 104.5)
    no_gps = place_obs(:coprinus_comatus_obs, inner, nil, nil)

    inner.update!(south: -55, east: 105)

    leaving.reload
    assert_equal(outer, leaving.location,
                 "Obs with GPS outside the shrunk box should move to the " \
                 "smallest Location containing its GPS")
    assert_equal(outer.name, leaving.where,
                 "Moved obs should cache its new Location's name")
    assert_equal(inner, staying.reload.location,
                 "Obs with GPS still inside the box should keep its Location")
    assert_equal(inner, no_gps.reload.location,
                 "Obs without GPS should keep its Location")
  end

  def test_shrinking_box_relocates_reflection_whose_margin_sticks_out
    outer, inner = create_nested_locations
    public_gps = { lat: -54.5, lng: 104.5, margin_m: 100_000.0 }
    reflection = place_obs(:minimal_unknown_obs, inner,
                           public_gps[:lat], public_gps[:lng])
    make_reflection(reflection, public_gps)

    inner.update!(south: -55, east: 105)

    assert_equal(outer, reflection.reload.location,
                 "Reflection whose GPS margin sticks out of the shrunk box " \
                 "should move to the smallest Location containing GPS " \
                 "plus margin")
  end

  def test_shrinking_box_relocates_obscured_reflection_by_public_gps
    outer, inner = create_nested_locations
    # Private GPS stays inside the shrunk box; the public point does not.
    reflection = place_obs(:minimal_unknown_obs, inner, -54.5, 104.5)
    make_reflection(reflection, { lat: -55.5, lng: 105.5, margin_m: 133.0 })

    inner.update!(south: -55, east: 105)

    assert_equal(outer, reflection.reload.location,
                 "Obscured reflection should be placed by its public GPS, " \
                 "not its private lat/lng")
  end

  def test_shrinking_box_leaves_hidden_reflection_without_public_gps
    _outer, inner = create_nested_locations
    reflection = place_obs(:minimal_unknown_obs, inner, -55.5, 105.5)
    reflection.update_columns(reflected_at: Time.zone.now, gps_hidden: true)

    inner.update!(south: -55, east: 105)

    assert_equal(inner, reflection.reload.location,
                 "A hidden reflection with no public GPS should not be " \
                 "placed by its private lat/lng")
  end

  def test_non_box_change_does_not_relocate_observations
    _outer, inner = create_nested_locations
    outside = place_obs(:minimal_unknown_obs, inner, -58, 108)

    inner.update!(notes: "New notes")

    assert_equal(inner, outside.reload.location,
                 "Saving a Location without changing its box should not " \
                 "move its Observations")
  end

  def test_growing_box_does_not_relocate_observations
    _outer, inner = create_nested_locations
    outside = place_obs(:minimal_unknown_obs, inner, -58, 108)

    inner.update!(north: -53)

    assert_equal(inner, outside.reload.location,
                 "Growing a Location's box should not move its Observations")
  end

  def albion
    locations(:albion)
  end

  def create_nested_locations
    outer = create_box_location("Outer Test Area", -50, -60, 110, 100)
    inner = create_box_location("Inner Test Area", -54, -56, 106, 104)
    [outer, inner]
  end

  def create_box_location(name, north, south, east, west)
    Location.create!(name:, scientific_name: name,
                     north:, south:, east:, west:) do |loc|
      loc.current_user = mary
    end
  end

  # Sets columns directly so the setup does not trigger save callbacks.
  def place_obs(fixture, loc, lat, lng)
    obs = observations(fixture)
    obs.update_columns(location_id: loc.id, where: loc.name, lat:, lng:)
    obs
  end

  def make_reflection(obs, public_gps)
    public_gps => { lat:, lng:, margin_m: }
    obs.update_columns(reflected_at: Time.zone.now, inat_public_lat: lat,
                       inat_public_lng: lng, inat_public_accuracy: margin_m)
  end

  def california
    locations(:california)
  end

  def earth
    locations(:unknown_location)
  end

  def perkatkun
    locations(:perkatkun)
  end

  def wrangel
    locations(:east_lt_west_location)
  end

  def do_contains_box(loc:, external_loc: nil,
                      regions: [locations(:unknown_location)])
    containers = Location.contains_box(**loc.bounding_box)

    assert_includes(containers, loc,
                    "Location #{loc.name} should contain itself")
    regions.each do |region|
      assert_includes(
        containers, region,
        "#{region.name} should contain #{loc.name}"
      )
    end
    return if external_loc.blank?

    assert_not_includes(
      containers, external_loc,
      "#{external_loc.name} shouldn't contain #{loc.name}"
    )
  end

  def test_hidden
    high = 60.234
    low = 60.123
    loc = Location.create!(
      hidden: true,
      name: "Somewhere Hidden",
      scientific_name: "Somewhere Hidden",
      north: high,
      south: low,
      east: high,
      west: low
    ) { |l| l.current_user = mary }
    assert_equal(loc.north, high.ceil(1))
    assert_equal(loc.south, low.floor(1))
    assert_equal(loc.east, high.ceil(1))
    assert_equal(loc.west, low.floor(1))
  end
end
