# frozen_string_literal: true

# Counts behind a Project's Analytics tab. The unit counted is the
# Occurrence: Observations in one Occurrence count once, and a field
# is filled when any member has it. An Observation in no Occurrence is
# a unit by itself. Excluded Observations are not in the Project's
# observations, so they are left out of every count but #excluded_count.
class Project::Analytics
  # A Location naming no county is specific when its box is smaller
  # than this, in km².
  SPECIFIC_AREA = 500
  COUNTY = /\bCos?\.(?=[,\s]|\z)|\bCount(?:y|ies)\b|\bParish\b/
  NOT_SLIP_FIELDS = [Observation.other_notes_key, :iNat_imported_data].freeze
  COLLECTOR_BOX = "Collector"

  Unit = Struct.new(:observations, :field_slip_id) do
    def on_slip? = field_slip_id.present?
  end

  ObsRow = Struct.new(:id, :occurrence_id, :lat, :location_id, :collector,
                      :notes) do
    def gps? = lat.present?
  end

  attr_reader :project

  def initialize(project)
    @project = project
  end

  def observation_count = rows.size

  def unit_count = units.size

  def excluded_count
    @excluded_count ||= project.excluded_observations.count
  end

  def slip_units = @slip_units ||= units.select(&:on_slip?)

  # Units not on a slip, split the way the has_occurrence filter splits
  # them: an Occurrence with one Observation counts as none.
  def occurrence_without_slip_count
    units.count { |unit| !unit.on_slip? && unit.observations.size > 1 }
  end

  def no_occurrence_count
    units.count { |unit| !unit.on_slip? && unit.observations.size == 1 }
  end

  def collector_count = count_slip_units { |obs| obs.collector.present? }

  def gps_count = count_slip_units(&:gps?)

  def specific_site_count
    count_slip_units { |obs| specific_site?(obs) }
  end

  # {Location => count} for slip units with no specific site, largest
  # first: the Locations to fix.
  def unspecific_locations
    counts = unspecific_location_counts
    locations = Location.where(id: counts.keys).index_by(&:id)
    counts.sort_by { |_, n| -n }.
      filter_map { |id, n| [locations[id], n] if locations[id] }.to_h
  end

  # {notes key => slip units with it filled}, for every key any slip
  # unit uses, most used first.
  def slip_field_counts
    @slip_field_counts ||=
      slip_units.flat_map { |unit| unit_keys(unit) }.tally.
      sort_by { |key, n| [-n, key.to_s] }.to_h
  end

  def sequence_count = count_units(sequence_obs_ids)

  def fungarium_record_count = count_units(fungarium_obs_ids)

  # Slips on slip units whose photos have no stored machine read.
  def slips_without_read_count = slip_reads.count { |_, reads| reads.empty? }

  # Slips whose stored reads all leave the Collector box empty.
  def slips_with_blank_collector_count
    slip_reads.count do |_, reads|
      reads.any? && reads.none? { |fields| fields[COLLECTOR_BOX].present? }
    end
  end

  private

  def rows
    @rows ||= project.observations.
              pluck(:id, :occurrence_id, :lat, :location_id, :collector,
                    :notes).
              map { |values| ObsRow.new(*values) }
  end

  def units
    @units ||= rows.group_by { |obs| obs.occurrence_id || "obs#{obs.id}" }.
               map { |key, members| Unit.new(members, unit_slips[key]) }
  end

  def unit_slips
    @unit_slips ||= Occurrence.where(id: rows.filter_map(&:occurrence_id).uniq).
                    pluck(:id, :field_slip_id).to_h
  end

  def unspecific_location_counts
    slip_units.
      reject { |unit| unit.observations.any? { |obs| specific_site?(obs) } }.
      flat_map { |unit| unit.observations.map(&:location_id).uniq }.tally
  end

  def unit_keys(unit)
    unit.observations.flat_map { |obs| filled_keys(obs) }.uniq
  end

  def count_slip_units(&block)
    slip_units.count { |unit| unit.observations.any?(&block) }
  end

  def count_units(obs_ids)
    units.count do |unit|
      unit.observations.any? do |obs|
        obs_ids.include?(obs.id)
      end
    end
  end

  def specific_site?(obs)
    obs.gps? || specific_location?(obs.location_id)
  end

  def specific_location?(location_id)
    location_specificity[location_id]
  end

  def location_specificity
    @location_specificity ||=
      Location.where(id: rows.filter_map(&:location_id).uniq).
      pluck(:id, :name, :box_area).
      to_h do |id, name, area|
        [id, name.match?(COUNTY) || (area.present? && area < SPECIFIC_AREA)]
      end
  end

  def filled_keys(obs)
    obs.notes.to_h.filter_map do |key, value|
      key if value.present? && NOT_SLIP_FIELDS.exclude?(key)
    end
  end

  def obs_ids = rows.map(&:id)

  def sequence_obs_ids
    Sequence.where(observation_id: obs_ids).distinct.
      pluck(:observation_id).to_set
  end

  def fungarium_obs_ids
    ObservationHerbariumRecord.where(observation_id: obs_ids).distinct.
      pluck(:observation_id).to_set
  end

  # {field_slip_id => [fields of each stored read]} for every slip on a
  # slip unit, reads taken from any member's photos.
  def slip_reads
    @slip_reads ||= begin
                      reads = reads_by_observation
                      slip_units.to_h do |unit|
                        [unit.field_slip_id,
                         unit.observations.flat_map do |obs|
                           reads[obs.id] || []
                         end]
                      end
                    end
  end

  def reads_by_observation
    member_ids = slip_units.flat_map(&:observations).map(&:id)
    image_obs = ObservationImage.where(observation_id: member_ids).
                pluck(:image_id, :observation_id).to_h
    FieldSlipExtract.where(image_id: image_obs.keys, status: "complete").
      pluck(:image_id, :data).
      group_by { |image_id, _| image_obs[image_id] }.
      transform_values do |pairs|
      pairs.map do |_, data|
        data.to_h["fields"] || {}
      end
    end
  end
end
