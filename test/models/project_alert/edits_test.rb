# frozen_string_literal: true

require("test_helper")

# What changed on an observation besides its name (#5878).
class ProjectAlert::EditsTest < UnitTestCase
  Edits = ProjectAlert::Edits

  def test_a_field_filled_in_or_changed_is_reported_and_one_emptied_is_not
    before = { "DNA" => "", "Odor" => "anise", "Host" => "oak",
               "Same" => "x" }
    after = { "DNA" => "ACGT", "Odor" => "garlic", "Host" => "",
              "Same" => " x ", "New" => "yes" }

    assert_equal([{ "kind" => Edits::FIELD_FILLED, "field" => "DNA" },
                  { "kind" => Edits::FIELD_CHANGED, "field" => "Odor" },
                  { "kind" => Edits::FIELD_FILLED, "field" => "New" }],
                 Edits.fields(before, after))
  end

  def test_a_move_past_a_kilometer_is_reported
    assert_equal([moved], location(place(42.0, -72.0), place(42.02, -72.0)))
    assert_empty(location(place(42.0, -72.0), place(42.005, -72.0)))
  end

  # A move inside the circle the point was only known to was always
  # possible.
  def test_a_move_within_the_old_accuracy_is_not
    before = place(42.0, -72.0, accuracy: 5000)

    assert_empty(location(before, place(42.02, -72.0, accuracy: 5000)))
    assert_equal([moved],
                 location(before, place(42.1, -72.0, accuracy: 5000)))
  end

  def test_another_location_is_a_move
    assert_equal([moved], location(place(nil, nil, location_id: 1),
                                   place(nil, nil, location_id: 2)))
    assert_empty(location(place(nil, nil, location_id: nil),
                          place(nil, nil, location_id: 2)))
  end

  def test_a_point_appearing_or_a_halved_accuracy_is_more_precise
    assert_equal([precise], location(place(nil, nil), place(42.0, -72.0)))
    assert_equal([precise], location(place(42.0, -72.0, accuracy: 1000),
                                     place(42.0, -72.0, accuracy: 100)))
    assert_empty(location(place(42.0, -72.0, accuracy: 1000),
                          place(42.0, -72.0, accuracy: 600)))
    assert_empty(location(place(42.0, -72.0), place(42.0, -72.0,
                                                    accuracy: 10)))
    assert_empty(location(place(42.0, -72.0), place(nil, nil)))
  end

  def test_hiding_is_the_whole_story_and_showing_is_not_news
    hidden = place(42.5, -72.0, accuracy: 30_000, hidden: true)

    assert_equal([{ "kind" => Edits::HIDDEN }],
                 location(place(42.0, -72.0, accuracy: 10), hidden))
    assert_empty(location(hidden, place(42.5, -72.0, accuracy: 30_000)))
  end

  def test_the_snapshot_lists_its_fields
    notes = { Observation.inat_snapshot_key =>
                "\nUser: someone\nObservation fields: \n" \
                "&nbsp;&nbsp;DNA Barcode ITS: ACGT\n" \
                "&nbsp;&nbsp;Odor: like: anise",
              Other: "&nbsp;&nbsp;Not: a field" }

    assert_equal({ "DNA Barcode ITS" => "ACGT", "Odor" => "like: anise" },
                 Edits.snapshot_fields(notes))
    assert_empty(Edits.snapshot_fields(nil))
  end

  def test_a_reflection_with_no_public_point_falls_back_to_its_own
    obs = Observation.new(lat: 42.0, lng: -72.0, gps_hidden: false)

    assert_equal([42.0, -72.0],
                 Edits.public_place(obs).then { |p| [p.lat, p.lng] })

    obs.inat_public_lat = 43.0
    obs.inat_public_lng = -73.0
    obs.inat_public_accuracy = 50

    assert_equal(place(43.0, -73.0, accuracy: 50.0),
                 Edits.public_place(obs))
  end

  def test_a_hidden_reflection_with_no_public_point_has_nothing_to_compare
    obs = Observation.new(lat: 42.0, lng: -72.0, gps_hidden: true)
    unknown = Edits.public_place(obs)

    assert_nil(unknown)

    randomized = place(42.2, -72.2, accuracy: 30_000, hidden: true)

    assert_empty(location(unknown, randomized))
    assert_equal([{ "kind" => Edits::HIDDEN }],
                 location(place(42.0, -72.0, accuracy: 10), unknown))
  end

  def test_an_update_reports_its_notes_fields_and_location
    obs = observations(:coprinus_comatus_obs)
    obs.update!(notes: obs.notes.merge(Other: "described again",
                                       Cap_color: "brown"),
                lat: 34.1, lng: -118.2)

    assert_equal([{ "kind" => Edits::FIELD_FILLED, "field" => "Cap color" },
                  precise],
                 Edits.of_update(obs))
  end

  def test_an_update_leaving_everything_alone_reports_nothing
    obs = observations(:coprinus_comatus_obs)
    obs.update!(specimen: !obs.specimen)

    assert_empty(Edits.of_update(obs))
  end

  def test_each_edit_reads_as_a_phrase
    assert_equal(:email_project_alert_what_field_changed.l(field: "Odor"),
                 Edits.phrase({ "kind" => Edits::FIELD_CHANGED,
                                "field" => "Odor" }))
    assert_equal(:email_project_alert_what_location_moved.l,
                 Edits.phrase(moved))
    assert_nil(Edits.phrase({ "kind" => "unknown" }))
  end

  private

  def place(lat, lng, accuracy: nil, hidden: false, location_id: nil)
    Edits::Place.new(lat: lat, lng: lng, accuracy: accuracy, hidden: hidden,
                     location_id: location_id)
  end

  def location(before, after) = Edits.location(before, after)

  def moved = { "kind" => Edits::MOVED }

  def precise = { "kind" => Edits::PRECISE }
end
