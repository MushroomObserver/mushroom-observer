# frozen_string_literal: true

require("test_helper")

class Project::AnalyticsTest < UnitTestCase
  # Four units in an otherwise empty Project:
  #   minimal_unknown_obs      on field_slip_one, collector, a vague site
  #   slip_two + slip_two_gps  on field_slip_two, a county site and GPS
  #   pair_one + pair_two      an Occurrence with no slip, a vague site,
  #                            an image on pair_two
  #   loner                    no Occurrence, a sequence and a record,
  #                            a vague site
  def setup
    super
    @project = projects(:empty_project)
    build_units
    @analytics = Project::Analytics.new(@project)
  end

  def test_overview_counts
    @project.excluded_observations << observations(:detailed_unknown_obs)

    assert_equal(4, @analytics.observation_count)
    assert_equal(2, @analytics.duplicate_count)
    assert_equal(1, @analytics.excluded_count)
  end

  def test_slip_units
    assert_equal(2, @analytics.slip_units.size)
  end

  def test_images_count_an_occurrence_once
    assert_equal(1, @analytics.image_count)
  end

  # Location data covers every unit, slip or not.
  def test_location_data_counts_an_occurrence_once
    assert_equal(1, @analytics.collector_count)
    assert_equal(1, @analytics.gps_count)
    assert_equal(1, @analytics.specific_site_count)
    assert_equal([@vague.id], @analytics.unspecific_location_ids)
  end

  def test_a_small_location_is_specific
    @vague.update_column(:box_area, 10)

    assert_equal(4, @analytics.specific_site_count)
    assert_empty(@analytics.unspecific_location_ids)
  end

  def test_a_collector_user_counts_as_a_collector
    observations(:owner_accepts_general_questions).
      update_columns(collector_user_id: users(:mary).id)

    assert_equal(2, @analytics.collector_count)
  end

  def test_slip_fields_skip_general_notes_and_form_artifacts
    assert_equal({ Substrate: 1, Habit: 1 }, @analytics.slip_field_counts)
  end

  def test_sequences_and_fungarium_records
    assert_equal(1, @analytics.sequence_count)
    assert_equal(1, @analytics.fungarium_record_count)
  end

  private

  def build_units
    build_slip_units
    build_pair
    build_loner
    build_images
  end

  def build_slip_units
    @vague = locations(:burbank)
    @vague.update_columns(box_area: 5000)
    county = locations(:albion)
    county.update_columns(name: "Albion, Mendocino Co., California, USA")

    add(:minimal_unknown_obs, collector: "Rolf", lat: nil,
                              location_id: @vague.id,
                              notes: { Substrate: "wood",
                                       Other: "general",
                                       Field_Slip_ID: "_name X_",
                                       Field_Slip_ID_By_id: "1" })
    add(:owner_accepts_general_questions, collector: nil, lat: nil,
                                          location_id: county.id, notes: {})
    add(:coprinus_comatus_obs,
        collector: nil, lat: 34.1, lng: -118.3, location_id: @vague.id,
        notes: { Habit: "single" },
        occurrence_id: occurrences(:occ_field_slip_two).id)
  end

  def build_pair
    first = observations(:agaricus_campestris_obs)
    occurrence = Occurrence.new(user: users(:rolf),
                                primary_observation: first)
    occurrence.save!(validate: false)
    add(:agaricus_campestris_obs, occurrence_id: occurrence.id,
                                  **vague_site)
    add(:agaricus_campestrus_obs, occurrence_id: occurrence.id,
                                  **vague_site)
  end

  # Only pair_two shows an image.
  def build_images
    Observation.where(id: @project.observations.ids).
      update_all(thumb_image_id: nil)
    observations(:agaricus_campestrus_obs).
      update_columns(thumb_image_id: images(:in_situ_image).id)
  end

  def build_loner
    loner = add(sequences(:local_sequence).observation, occurrence_id: nil,
                                                        **vague_site)
    ObservationHerbariumRecord.
      where(observation_id: @project.observations.select(:id)).delete_all
    ObservationHerbariumRecord.create!(
      observation: loner,
      herbarium_record: herbarium_records(:interesting_unknown)
    )
  end

  def vague_site = { lat: nil, location_id: @vague.id }

  def add(fixture, **columns)
    obs = fixture.is_a?(Observation) ? fixture : observations(fixture)
    obs.update_columns(**columns) if columns.any?
    ProjectObservation.create!(project: @project, observation: obs)
    obs
  end
end
