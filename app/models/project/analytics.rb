# frozen_string_literal: true

# Counts behind a Project's Analytics tab. Observations in one
# Occurrence count once, as the Observations tab and index do, and a
# field is filled when any of them has it. Excluded Observations are
# not in the Project's observations, so they are left out of every
# count but #excluded_count.
class Project::Analytics
  # A Location naming no county is specific when its box is smaller
  # than this, in km².
  SPECIFIC_AREA = 500
  COUNTY = /\bCos?\.(?=[,\s]|\z)|\bCount(?:y|ies)\b|\bParish\b/
  # Field_Slip_ID holds the consensus name as of the last save from the
  # field slip page, and Field_Slip_ID_By_id is the hidden id the ID By
  # autocompleter submits; neither is something written on a slip.
  NOT_SLIP_FIELDS = [Observation.other_notes_key, :iNat_imported_data,
                     :Field_Slip_ID, :Field_Slip_ID_By_id].freeze

  Unit = Struct.new(:observations, :field_slip_id) do
    def on_slip? = field_slip_id.present?
  end

  ObsRow = Struct.new(:id, :occurrence_id, :lat, :location_id,
                      :thumb_image_id, :notes) do
    def gps? = lat.present?

    def image? = thumb_image_id.present?
  end

  attr_reader :project

  def initialize(project)
    @project = project
  end

  def observation_count = units.size

  # Occurrences holding more than one Observation.
  def duplicate_count = units.count { |unit| unit.observations.size > 1 }

  def excluded_count
    @excluded_count ||= project.excluded_observations.count
  end

  def slip_units = @slip_units ||= units.select(&:on_slip?)

  # Slip units a Field Slip read shows a collector on. An unread slip
  # says nothing either way, so it counts as empty.
  def collector_count
    read = Observation.where(id: obs_ids).with_slip_read("Collector").
           pluck(:id).to_set
    count_slip_units { |obs| read.include?(obs.id) }
  end

  def image_count = units.count { |unit| unit.observations.any?(&:image?) }

  def gps_count = units.count { |unit| unit.observations.any?(&:gps?) }

  def specific_site_count = units.size - unspecific_units.size

  # Locations of the Observations with no specific site.
  def unspecific_location_ids
    unspecific_units.
      flat_map { |unit| unit.observations.map(&:location_id) }.uniq.compact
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

  private

  def unspecific_units
    @unspecific_units ||= units.reject do |unit|
      unit.observations.any? { |obs| specific_site?(obs) }
    end
  end

  def rows
    @rows ||= project.observations.
              pluck(:id, :occurrence_id, :lat, :location_id,
                    :thumb_image_id, :notes).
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
end
