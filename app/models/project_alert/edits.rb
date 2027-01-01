# frozen_string_literal: true

class ProjectAlert
  # What changed on an observation besides its name, worked out from
  # its state before and after a change (#5878): a data field filled
  # in or changed, and the location moved, made more precise or
  # hidden. Each edit is a Hash with String keys, the form the alert
  # row stores it in.
  #
  # A field emptied, a location widened and a location shown again
  # are not reported: none of them makes an observation more useful
  # to a coordinator.
  module Edits
    FIELD_FILLED = "field_filled"
    FIELD_CHANGED = "field_changed"
    MOVED = "location_moved"
    PRECISE = "location_precise"
    HIDDEN = "location_hidden"

    # A move smaller than this is a correction within the same spot.
    MOVE_METERS = 1000

    PHRASES = {
      FIELD_FILLED => :email_project_alert_what_field_filled,
      FIELD_CHANGED => :email_project_alert_what_field_changed,
      MOVED => :email_project_alert_what_location_moved,
      PRECISE => :email_project_alert_what_location_precise,
      HIDDEN => :email_project_alert_what_location_hidden
    }.freeze

    # Where an observation is, as far as these edits care. `accuracy`
    # is in meters, nil when unknown; `location_id` is MO's Location,
    # which a reflection's comparison leaves out. A nil Place is a
    # hidden one whose point MO has no record of: there is nothing to
    # measure a move or a change of precision against.
    Place = Data.define(:lat, :lng, :accuracy, :hidden, :location_id) do
      def initialize(lat:, lng:, hidden:, accuracy: nil, location_id: nil)
        super
      end

      def point? = !lat.nil? && !lng.nil?
    end

    # A field line in the iNaturalist snapshot, as `Inat::Obs` writes
    # it.
    SNAPSHOT_FIELD = /^&nbsp;&nbsp;(?<name>[^:\n]+): (?<value>.*)$/

    # `before` and `after` map a field name to its value.
    def self.fields(before, after)
      after.filter_map do |name, value|
        next if value.to_s.strip.empty?

        old = before[name].to_s.strip
        next if old == value.to_s.strip

        { "kind" => old.empty? ? FIELD_FILLED : FIELD_CHANGED,
          "field" => name }
      end
    end

    # A location being hidden is the whole story: the point iNaturalist
    # shows for it is randomized, so a move or a change of accuracy
    # alongside says nothing.
    def self.location(before, after)
      return [{ "kind" => HIDDEN }] if newly_hidden?(before, after)
      return [] unless before && after

      [(MOVED if moved?(before, after)),
       (PRECISE if more_precise?(before, after))].
        compact.map { |kind| { "kind" => kind } }
    end

    # The edits a save of an MO observation made.
    def self.of_update(obs)
      changes = obs.saved_changes
      notes = changes["notes"]
      field_edits = notes ? fields(*notes.map { |hash| note_fields(hash) }) : []
      field_edits + location(place_before(obs, changes), place_of(obs))
    end

    # The observation fields an imported observation's snapshot lists.
    def self.snapshot_fields(notes)
      text = notes.to_h[Observation.inat_snapshot_key].to_s
      text.scan(SNAPSHOT_FIELD).to_h
    end

    # Where a reflection is, as iNaturalist shows it to anyone. One
    # imported before MO kept the public point falls back to MO's
    # coordinates, so a point it always had does not read as one
    # appearing. A hidden one cannot: MO holds the private point, not
    # the randomized one iNaturalist shows.
    def self.public_place(obs)
      hidden = obs.gps_hidden
      return public_point_of(obs, hidden) if obs.inat_public_lat
      return nil if hidden

      Place.new(lat: obs.lat, lng: obs.lng, hidden: hidden)
    end

    def self.public_point_of(obs, hidden)
      Place.new(lat: obs.inat_public_lat, lng: obs.inat_public_lng,
                accuracy: obs.inat_public_accuracy, hidden: hidden)
    end

    def self.phrase(edit)
      PHRASES[edit["kind"]]&.l(field: edit["field"].to_s)
    end

    # Other notes are the description, which is not a data field.
    def self.note_fields(notes)
      skip = [Observation.other_notes_key,
              Observation.inat_snapshot_key].map(&:to_s)
      notes.to_h.reject { |key, _value| skip.include?(key.to_s) }.
        transform_keys { |key| key.to_s.tr("_", " ") }
    end

    def self.place_of(obs)
      Place.new(lat: obs.lat, lng: obs.lng, hidden: obs.gps_hidden,
                location_id: obs.location_id)
    end

    def self.place_before(obs, changes)
      old = ->(attr) { changes.key?(attr) ? changes[attr].first : obs[attr] }
      Place.new(lat: old.call("lat"), lng: old.call("lng"),
                hidden: old.call("gps_hidden"),
                location_id: old.call("location_id"))
    end

    def self.newly_hidden?(before, after)
      hidden?(after) && !hidden?(before)
    end

    def self.hidden?(place) = place.nil? || place.hidden

    def self.moved?(before, after)
      return true if other_location?(before, after)
      return false unless before.point? && after.point?

      meters(before, after) > [MOVE_METERS, before.accuracy.to_f].max
    end

    def self.other_location?(before, after)
      before.location_id && after.location_id &&
        before.location_id != after.location_id
    end

    def self.more_precise?(before, after)
      return after.point? unless before.point?
      return false unless before.accuracy && after.accuracy

      after.accuracy < before.accuracy / 2.0
    end

    def self.meters(before, after)
      Haversine.distance(before.lat.to_f, before.lng.to_f,
                         after.lat.to_f, after.lng.to_f).to_meters
    end

    private_class_method :public_point_of, :note_fields, :place_of,
                         :place_before, :newly_hidden?, :hidden?, :moved?,
                         :other_location?,
                         :more_precise?, :meters
  end
end
