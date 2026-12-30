# frozen_string_literal: true

#
#  = Inat::Obs Object
#
#  Represents the result of an iNat API search for one observation,
#  mapping iNat key/values to MO Observation attributes
#
#  == Instance methods and attribute keys
#
#  === iNat attributes & associations
#
#  obs::                 The iNat observation data
#  [:id]                 iNat observation id
#  [:identifications]    array of identifications, taxa need not be unique
#  [:location]           lat, lng Nat fudges this for obscured observations
#                        Cf. [:private_location]
#                        https://help.inaturalist.org/en/support/solutions/articles/151000169938-what-is-geoprivacy-what-does-it-mean-for-an-observation-to-be-obscured-
#  inat_obs_fields::       array of fields, each field a hash. == [:ofvs]
#  inat_prov_name_field::  (first) Provisional Species Name field
#  [:observation_photos]   array of photos
#  [:place_guess]          iNat's best guess at the location
#  [:private_location]     lat, lng. Cf. [:location]
#  inat_prov_name::        provisional species name
#  [:positional_accuracy]  unblurred accuracy of [:location] in meters.
#  [:public_positional_accuracy] blurred for obscured observations
#  [:quality_grade]        casual, needs id, research
#  [:tags]                 array of tags
#  [:taxon]                taxon hash
#  inat_taxon_name::       iNat's name for the observation [:taxon]
#  inat_taxon_rank::       iNat's rank for the observation [:taxon]
#  [:user][:login]         username
#
#  == MO attributes
#  gps_hidden
#  license::
#  lat
#  lng
#  location
#  name
#  name_id
#  notes
#  skeleton_notes
#  skeleton_omissions
#  text_name
#  when
#  where
#
# == Other mappings used in MO Observations
#
#  dqa::                  data quality grade
#  provisional_name::     MO text_name corresponding to inat_prov_name
#  snapshot::             summary of state of Inat observation
#  suggested_id_names::   suggested id taxon names
#
# == Utilities
#
#  importable?::  Is it importable to MO?
#
class Inat
  class Obs
    include Inat::Constants

    # Allow hash key access to the iNat observation data
    delegate :[], to: :@obs
    delegate :[]=, to: :@obs

    delegate :name, to: :@obs_taxon
    delegate :text_name, to: :name, allow_nil: true

    def initialize(imported_inat_obs_data)
      @obs = JSON.parse(imported_inat_obs_data, symbolize_names: true)
      @obs_taxon = Inat::Taxon.new(@obs[:taxon])
    end

    ########## iNat attributes

    # convenience method with descriptive, non-cryptic name
    def inat_obs_fields = @obs[:ofvs]

    # The field hash for a given field name
    def inat_obs_field(name)
      inat_obs_fields.find { |field| field[:name] == name }
    end

    # Value of the "Mushroom Observer URL" observation field, or nil.
    # Looked up by field id — the display name is localizable on iNat.
    def mo_url_field_value
      inat_obs_fields&.find do |field|
        field[:field_id] == MO_URL_OBSERVATION_FIELD_ID
      end&.dig(:value)
    end

    # NOTE: Fixes ABC count of `snapshot` because
    # inat_taxon_name is one fewer Branch than self[:taxon][:name]
    def inat_taxon_name = @obs_taxon[:name]

    def inat_taxon_rank = @obs_taxon[:rank]

    ########## MO attributes

    # disable cop because gps_hidden is a pseudo-attribute
    # rubocop:disable-next Naming/PredicateMethod
    def gps_hidden = @obs[:geoprivacy].present?

    # True when iNat has blurred the public coordinate for any reason --
    # user geoprivacy OR automatic taxon geoprivacy (which #gps_hidden,
    # reading only :geoprivacy, misses). iNat's :obscured folds both. A
    # missing flag is treated as obscured, so an unexpected response keeps
    # a blurred coordinate from overwriting MO's accurate one (#4215).
    def obscured? = @obs[:obscured] != false

    def license = Inat::License.new(@obs[:license_code]).mo_license

    def notes
      { snapshot_key => snapshot,
        Other: cleaned_description }
    end

    # A skeleton copies no copyrightable content -- neither Description
    # nor Observation Field(s) -- only the factual snapshot.
    def skeleton_notes
      { snapshot_key => snapshot(obs_fields: false) }
    end

    # What a skeleton of this obs leaves out, for its "On iNaturalist"
    # panel. String keys, since Observation#skeleton_omissions is a JSON
    # column. imported_photo_ids: iNat photo ids the skeleton already has
    # an MO image of (see Inat::PhotoImporter.imported_photo_ids).
    # opted_out: the observer opted out of MO, so every photo is left out.
    def skeleton_omissions(imported_photo_ids: [], opted_out: false)
      { "login" => self[:user][:login],
        "images" => omitted_photo_count(imported_photo_ids, opted_out),
        "obs_fields" => without_mo_url_field(inat_obs_fields).size,
        "description" => cleaned_description.present?,
        "sequences" => sequences.present? }
    end

    def omitted_photo_count(imported_photo_ids, opted_out)
      Array(self[:observation_photos]).count do |obs_photo|
        opted_out || (obs_photo.dig(:photo, :license_code).blank? &&
          imported_photo_ids.exclude?(obs_photo[:photo_id].to_s))
      end
    end
    private :omitted_photo_count

    # Observation form requires a "normalized" key (no spaces) for Notes
    # parts. See Observation.inat_snapshot_key for why this is pinned
    # to MO.default_locale.
    def snapshot_key
      Observation.inat_snapshot_key
    end
    private :snapshot_key

    # Pattern matches the legacy back-link annotations MO/Pulk's mirror
    # script wrote into iNat observation descriptions. Re-importing one
    # of those obs after the dedup gap (#4221) round-trips the line back
    # into MO as part of the Other notes — leaving self-referential
    # entries like "Imported by Mushroom Observer 2024-12-17". Strip
    # them here so the user-visible notes stay clean.
    MO_BACK_LINK_LINE_PATTERN = %r{
      ^[ \t]*
      (?:Imported\s+by\s+Mushroom\s+Observer\s+\d{4}-\d{2}-\d{2}
       | https?://(?:www\.)?mushroomobserver\.org/(?:obs|observations)/\d+/?)
      [ \t]*\n?
    }x

    def cleaned_description
      description = self[:description]
      return "" if description.nil?

      description.
        # strip p tags to avoid messing up textile and keep
        # notes source clean
        gsub(%r{</?p>}, "").
        # normalize CRLF so the back-link pattern matches whether the
        # iNat description was line-broken with \n or \r\n
        gsub("\r\n", "\n").
        # strip MO back-link annotations from prior imports (#4221)
        gsub(MO_BACK_LINK_LINE_PATTERN, "").
        # Collapse runs of blank lines to a single blank line (textile
        # renders the blank line as a paragraph break). A former
        # "<!--- blank line(s) removed --->" marker rendered as visible junk
        # and its hyphens opened textile strikethrough spans when paired with
        # hyphens in the description (#4536).
        #   manually typed blank lines appear as `\r\n\r\n` in iNat notes
        #   Pulk's mirror script inserts `\n\n` in iNat notes
        gsub(/(\r?\n){2,}/, "\n\n")
    end

    # MO Location with min bounding rectangle
    # of iNat location blurred by public accuracy
    def location
      return nil if self[:location].blank?

      ::Location.contains_box(north: blurred_north,
                              south: blurred_south,
                              east: blurred_east,
                              west: blurred_west).
        min_by { |loc| location_box(loc).calculate_area }
    end

    private

    # These give a good approximation of the iNat blurred bounding box
    def blurred_north = [lat + public_accuracy_in_degrees[:lat] / 2, 90].min

    def blurred_south = [lat - public_accuracy_in_degrees[:lat] / 2, -90].max

    def blurred_east
      ((lng + public_accuracy_in_degrees[:lng] / 2 + 180) % 360) - 180
    end

    def blurred_west
      ((lng - public_accuracy_in_degrees[:lng] / 2 + 180) % 360) - 180
    end

    # copied from Autocomplete::ForLocationContaining
    def location_box(loc)
      Mappable::Box.new(north: loc[:north], south: loc[:south],
                        east: loc[:east], west: loc[:west])
    end

    public

    def lat = point(self[:private_location] || self[:location])&.first
    def lng = point(self[:private_location] || self[:location])&.second

    # Observation columns for iNat's public lat, lng, and accuracy, which
    # are blurred for obscured observations. nil if iNat lacks a location.
    def public_gps_attributes
      public_lat, public_lng = point(self[:location])
      { inat_public_lat: public_lat, inat_public_lng: public_lng,
        inat_public_accuracy: self[:public_positional_accuracy]&.to_f }
    end

    # [lat, lng] from an iNat "lat,lng" string, or nil when it is blank.
    def point(lat_lng) = lat_lng.presence&.split(",")&.map(&:to_f)
    private :point

    def sequences
      # NOTE: 2024-06-19 jdc. Need more investigation/test to handle
      # field[:value] blank or not a (pure) lists of bases
      # https://github.com/MushroomObserver/mushroom-observer/issues/2232
      # NTOE: 2024-06-19 jdc. Can we figure out the following?
      # archive, accession fields
      # Memoized: scanning the obs fields is pure and the fields don't
      # change during an import, so both callers (naming_vote and
      # add_inat_sequences) reuse one extraction.
      @sequences ||=
        Inat::SequenceFieldDetector.extract_sequences(inat_obs_fields)
    end

    def specimen?
      false

      # Disable specimen detection until I can find a better algorithm
      # the Inat Observation Field "Voucher Specimen Taken" is not reliable
      # because the iNat practice is to use this field to mean other things
      # like "sampled for DNA analysis" rather than "collected as a specimen"

      # field = inat_obs_field("Voucher Specimen Taken")
      # field.present? && field[:value] == "Yes"
    end

    def when
      observed_on = @obs[:observed_on_details]
      return nil if observed_on.nil?

      ::Date.new(observed_on[:year], observed_on[:month], observed_on[:day])
    end

    def where = self[:place_guess]

    ########## Other mappings used in MO Observations

    # some iNat Observation Fields used for the collector(s) name
    # https://www.inaturalist.org/observation_fields?commit=Search&page=1&q=collector&utf8=%E2%9C%93
    # iNat Observation fields are a mess, with lots of duplication
    INAT_COLLECTOR_FIELDS = [
      "Collector's name", # 2025 Continental MycoBlitz
      "Collector’s Name", # right single quote
      "Collector Names",
      "Names of Collectors",
      "Collector's Full Name",
      "Collector",
      "Name of collector",
      "Original Collector/Observer",
      "Collector name",
      "Collectors Name",
      "Original Collector/ Observer"
    ].freeze

    def collector
      INAT_COLLECTOR_FIELDS.each do |field_name|
        if inat_obs_field(field_name).present?
          return inat_obs_field(field_name)[:value]
        end
      end

      self[:user][:login]
    end

    # Whether `collector` came from an iNat collector field or, lacking
    # one, the iNat login (an ObservationParticipant source).
    def collector_source
      if INAT_COLLECTOR_FIELDS.any? { |name| inat_obs_field(name).present? }
        :inat_field
      else
        :inat_login
      end
    end

    def dqa
      case self[:quality_grade]
      when "research"
        :inat_dqa_research.l
      when "needs_id"
        :inat_dqa_needs_id.l
      when "casual"
        :inat_dqa_casual.l
      end
    end

    # The MO text_name for an iNat provisional species name. None when the
    # Observation Taxon is provisional: it outranks the field (#2892).
    def provisional_name
      return nil if inat_prov_name.blank? || provisional_taxon?

      inat_prov_name
    end

    def provisional_taxon? = @obs_taxon[:provisional] == true

    # The value of the iNat "Species Name Override" observation field, or nil.
    # When present it outranks the provisional name and the Observation Taxon
    # as the lead naming. (#4533)
    def name_override
      return nil if inat_obs_fields.blank?

      field = inat_obs_field("Species Name Override")
      field.present? ? field[:value].presence : nil
    end

    # derive a provisional name from some specific Observation Fields
    # NOTE: iNat allows only 1 obs field with a given :name per obs,
    # so there can be only 1 Provisional Species Name per obs.
    # NOTE: Edge case -- obs also has Provisional Genus Name, etc.
    # NOTE: I assume iNat users will add only 1 provisional name per obs.
    def inat_prov_name
      prov_name_field = inat_prov_name_field
      return nil if prov_name_field.blank?

      prov_name_field[:value]
    end

    def inat_prov_name_field
      obs_fields = inat_obs_fields
      return nil if obs_fields.blank?

      inat_obs_fields.
        find { |field| field[:name] =~ /^Provisional Species Name/ }
    end

    def snapshot(obs_fields: true)
      # add a newline to separate snapshot caption from its subparts
      "\n#{snapshot_raw_str(obs_fields).gsub(/^\s+/, "")}".
        chomp # prevent extra blank line before Other part
    end

    def snapshot_raw_str(include_obs_fields)
      result = "#{copyright}\n"
      snapshot_parts(include_obs_fields).each do |label, value|
        result += "#{label.to_sym.l.upcase_first}: #{value}\n"
      end
      result.
        chomp # prevent blank line between Snapshot and :Other Notes fields
    end
    private :snapshot_raw_str

    def snapshot_parts(include_obs_fields)
      parts = {
        user: self[:user][:login],
        observed: self.when,
        show_observation_inat_lat_lng: lat_lon_accuracy,
        place: snapshot_place,
        id: inat_taxon_name,
        dqa: dqa,
        show_observation_inat_suggested_ids: suggested_id_names
      }
      return parts unless include_obs_fields

      parts.merge(observation_fields: obs_fields(inat_obs_fields))
    end
    private :snapshot_parts

    def snapshot_place
      if @obs[:geoprivacy] == "private"
        :inat_geoprivacy_private.l
      else
        self[:place_guess]
      end
    end
    private :snapshot_place

    def copyright
      name = self[:user][:name].presence || self[:user][:login]
      code = self[:license_code]
      if code.blank?
        return "#{OBS_COPYRIGHT_LABEL} #{name} - #{ALL_RIGHTS_RESERVED}"
      end

      "#{OBS_COPYRIGHT_LABEL} #{name} (\"#{code}\":#{license.url})"
    end
    private :copyright

    def suggested_id_names
      "\n#{
        self[:identifications].each_with_object([]) do |ident, ary|
          ident_taxon = Inat::Taxon.new(ident[:taxon])
          display = ident_display(ident_taxon, ident[:taxon])
          ary << "&nbsp;&nbsp;#{display} " \
                 "by #{ident[:user][:login]} " \
                 "#{ident[:created_at_details][:date]}"
        end.join("\n")
      }"
    end

    def ident_display(taxon, taxon_hash)
      if taxon.importable?
        "_#{taxon.name&.text_name || taxon_hash[:name]}_"
      else
        "\"_#{taxon_hash[:name]}_\":#{SITE}/taxa/#{taxon_hash[:id]}"
      end
    end
    private :ident_display

    def lat_lon_accuracy
      "#{self[:location]} +/-#{self[:public_positional_accuracy]} m"
    end

    # Excludes MO's own "Mushroom Observer URL" back-link (field 5005): MO
    # writes it onto the iNat obs after import, so keeping it here would
    # make every back-linked reflection's snapshot differ from its stored
    # (pre-back-link) form on the first resync. The snapshot mirrors iNat's
    # own data, not MO's annotations of it.
    def obs_fields(fields)
      fields = without_mo_url_field(fields)
      return :none.t if fields.empty?

      "\n#{one_line_per_field(fields)}"
    end

    def without_mo_url_field(fields)
      Array(fields).reject { |f| f[:field_id] == MO_URL_OBSERVATION_FIELD_ID }
    end
    private :without_mo_url_field

    def one_line_per_field(fields)
      fields.map { |f| "&nbsp;&nbsp;#{f[:name]}: #{f[:value]}" }.
        join("\n")
    end

    ########## Utilities

    def public_accuracy_in_degrees
      accuracy_in_meters = (self[:public_positional_accuracy] || 0).to_f

      { lat: accuracy_in_meters / 111_111,
        lng: accuracy_in_meters / 111_111 * Math.cos(to_rad(lat)) }
    end

    def to_rad(degrees) = degrees * Math::PI / 180.0
    private :to_rad

    def importable? = taxon_importable? && observed_on_present?

    def taxon_importable? = @obs_taxon.importable?
    def observed_on_present? = !observed_on_missing?
    def observed_on_missing? = self.when.nil?
  end
end
