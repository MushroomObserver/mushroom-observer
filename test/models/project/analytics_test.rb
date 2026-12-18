# frozen_string_literal: true

require("test_helper")

class Project::AnalyticsTest < UnitTestCase
  # Four units in an otherwise empty Project:
  #   slip_obs                 on field_slip_one, collector, a vague site
  #   slip_two + slip_two_gps  on field_slip_two, a county site and GPS
  #   pair_one + pair_two      an Occurrence with no slip
  #   loner                    no Occurrence, a sequence and a record
  def setup
    super
    @project = projects(:empty_project)
    build_units
    @analytics = Project::Analytics.new(@project)
  end

  def test_overview_counts
    @project.excluded_observations << observations(:detailed_unknown_obs)

    assert_equal(6, @analytics.observation_count)
    assert_equal(4, @analytics.unit_count)
    assert_equal(1, @analytics.excluded_count)
  end

  def test_slip_partition
    assert_equal(2, @analytics.slip_units.size)
    assert_equal(1, @analytics.occurrence_without_slip_count)
    assert_equal(1, @analytics.no_occurrence_count)
  end

  def test_key_data_counts_an_occurrence_once
    assert_equal(1, @analytics.collector_count)
    assert_equal(1, @analytics.gps_count)
    assert_equal(1, @analytics.specific_site_count)
    assert_equal({ @vague => 1 }, @analytics.unspecific_locations)
  end

  def test_a_small_location_is_specific
    @vague.update_column(:box_area, 10)

    assert_equal(2, @analytics.specific_site_count)
    assert_empty(@analytics.unspecific_locations)
  end

  def test_slip_fields_skip_general_notes
    assert_equal({ Substrate: 1, Habit: 1 }, @analytics.slip_field_counts)
  end

  def test_sequences_and_fungarium_records
    assert_equal(1, @analytics.sequence_count)
    assert_equal(1, @analytics.fungarium_record_count)
  end

  def test_slip_reads
    assert_equal(1, @analytics.slips_without_read_count)
    assert_equal(1, @analytics.slips_with_blank_collector_count)
  end

  def test_a_read_with_a_collector_is_not_blank
    FieldSlipExtract.find_by(image: @read_image).
      update!(data: { "fields" => { "Collector" => "Rolf Singer" } })

    assert_equal(0, @analytics.slips_with_blank_collector_count)
  end

  private

  def build_units
    build_slip_units
    build_pair
    build_loner
  end

  def build_slip_units
    @vague = locations(:burbank)
    @vague.update_columns(box_area: 5000)
    county = locations(:albion)
    county.update_columns(name: "Albion, Mendocino Co., California, USA")

    slip_obs = add(:minimal_unknown_obs, collector: "Rolf", lat: nil,
                                         location_id: @vague.id,
                                         notes: { Substrate: "wood",
                                                  Other: "general" })
    add(:owner_accepts_general_questions, collector: nil, lat: nil,
                                          location_id: county.id, notes: {})
    add(:coprinus_comatus_obs,
        collector: nil, lat: 34.1, lng: -118.3, location_id: @vague.id,
        notes: { Habit: "single" },
        occurrence_id: occurrences(:occ_field_slip_two).id)
    attach_read(slip_obs)
  end

  def build_pair
    first = observations(:agaricus_campestris_obs)
    occurrence = Occurrence.new(user: users(:rolf),
                                primary_observation: first)
    occurrence.save!(validate: false)
    add(:agaricus_campestris_obs, occurrence_id: occurrence.id)
    add(:agaricus_campestrus_obs, occurrence_id: occurrence.id)
  end

  def build_loner
    loner = add(sequences(:local_sequence).observation, occurrence_id: nil)
    ObservationHerbariumRecord.
      where(observation_id: @project.observations.select(:id)).delete_all
    ObservationHerbariumRecord.create!(
      observation: loner,
      herbarium_record: herbarium_records(:interesting_unknown)
    )
  end

  def add(fixture, **columns)
    obs = fixture.is_a?(Observation) ? fixture : observations(fixture)
    obs.update_columns(**columns) if columns.any?
    ProjectObservation.create!(project: @project, observation: obs)
    obs
  end

  def attach_read(obs)
    @read_image = images(:in_situ_image)
    ObservationImage.create!(observation: obs, image: @read_image)
    FieldSlipExtract.create!(image: @read_image, user: users(:rolf),
                             provider: "test", model: "test",
                             data: { "fields" => { "Collector" => "" } })
  end
end
