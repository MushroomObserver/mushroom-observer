# frozen_string_literal: true

#
#  = Location Model
#
#  Model to describe a location.  Locations are rectangular regions, not
#  points, with an associated free-form description.
#
#  == Version
#
#  Changes are kept in the "location_versions" table using
#  ActiveRecord::Acts::Versioned.
#
#  == Attributes
#
#  id::           (-) Locally unique numerical id, starting at 1.
#  created_at::   (-) Date/time it was first created.
#  updated_at::   (V) Date/time it was last updated.
#  user::         (V) User that created it.
#  version::      (V) Version number.
#  ---
#  name::         (V) Name, e.g.: "Lacy Park, Los Angeles Co., California, USA"
#  north::        (V) North edge in degrees north, e.g. 37.8233
#  south::        (V) South edge in degrees north, e.g. 37.8035
#  east::         (V) East edge in degrees east, e.g. -122.173
#  west::         (V) West edge in degrees east, e.g. -122.204
#  high::         (V) Maximum elevation in meters, e.g. 100
#  low::          (V) Minimum elevation in meters, e.g. 0
#  notes::        (V) Arbitrary extra notes supplied by User.
#  hidden::       (V) Should observation with this location be hidden
#  box_area::     (-) Area of the box in square kilometers.
#
#  ('V' indicates that this attribute is versioned in past_locations table.)
#
#  == Class methods
#
#  clean_name::         Clean a name before doing searches on it.
#
#  == Scopes
#
#  created_at("yyyy-mm-dd", "yyyy-mm-dd")
#  updated_at("yyyy-mm-dd", "yyyy-mm-dd")
#  name_has(place_name)
#  region(place_name)
#  in_box(north:, south:, east:, west:)
#
#  == Instance methods
#
#  interests::          Interests in this Location.
#  observations::       Observations at this Location.
#  species_lists::      SpeciesLists at this Location.
#  herbaria::           Herbaria at this location (typically no more than one).
#  users::              Users who have claimed this as their profile location.
#
#  ==== Lat/long methods
#  north_west::         [north, west]
#  north_east::         [north, east]
#  south_west::         [south, west]
#  south_east::         [south, east]
#  center::             [n+s/2, e+w/2]
#  tweak::              Expand extents to include the given point.
#  parse_latitude::     Validate and parse latitude from a string.
#  parse_longitude::    Validate and parse longitude from a string.
#  parse_altitude::     Validate and parse altitude from a string.
#  found_here?::        Was the given obs found here?
#
#  ==== Name methods
#  display_name::       +name+ reformated based on user's preference.
#  text_name::          Plain-text version of +display_name+.
#  format_name::        Alias for +display_name+ (for compatibility).
#  unique_text_name::   (same thing, with id tacked on to make unique)
#  unique_format_name:: (same thing, with id tacked on to make unique)
#
#  ==== Attachments
#  versions::           Old versions.
#  description::        Main LocationDescription.
#  descriptions::       Alternate LocationDescription's.
#  interests::          Interests in this Location.
#  observations::       Observations using this Location as consensus.
#  mergable?::          Is it safe to merge this Location into another.
#
#  == Callbacks
#
#  create_description:: After create: create (empty) official NameDescription.
#  notify_users::       After save: send email notification.
#
################################################################################
class Location < AbstractModel # rubocop:disable Metrics/ClassLength
  require("acts_as_versioned")

  include Scopes
  include Interested

  # Shared with LocationDescription#notify_users, which gets each
  # role's user list a different way (admins/authors/etc. directly,
  # vs. this file's descriptions.map(&:role) aggregate) but notifies
  # on the same preference flags.
  ROLE_PREFS = { admin: :email_locations_admin,
                 author: :email_locations_author,
                 editor: :email_locations_editor }.freeze

  belongs_to :description, class_name: "LocationDescription", # (main one)
                           optional: true
  belongs_to :rss_log
  belongs_to :user

  has_many :descriptions, -> { order(num_views: :desc) },
           class_name: "LocationDescription",
           inverse_of: :location
  has_many :comments,  as: :target, dependent: :destroy, inverse_of: :target
  has_many :interests, as: :target, dependent: :destroy, inverse_of: :target
  has_many :observations
  has_many :projects
  has_many :project_aliases, as: :target, dependent: :destroy
  has_many :species_lists
  has_many :herbaria     # should be at most one, but nothing preventing more
  has_many :users        # via profile location

  # Columns whose change creates a new `Location::Version` row.
  # Companion to the gem's `non_versioned_columns` setting below.
  VERSIONED_COLUMNS = %w[
    name
    north
    south
    west
    east
    high
    low
    notes
    box_area
    center_lat
    center_lng
  ].freeze

  # See Name: delete_all the versions on destroy so they don't dangle.
  acts_as_versioned(if_changed: VERSIONED_COLUMNS,
                    association_options: { dependent: :delete_all })
  non_versioned_columns.push(
    "created_at",
    "updated_at",
    "num_views",
    "last_view",
    "ok_for_export",
    "rss_log_id",
    "description_id",
    "locked",
    "hidden"
  )

  before_validation :derive_missing_name_field
  before_save :calculate_box_area_and_center
  before_save :remember_first_version_for_current_user
  before_update :update_observation_cache
  after_update :notify_users
  after_update :relocate_observations_outside_box

  SEARCHABLE_FIELDS = [
    :name, :notes
  ].freeze

  # Automatically log standard events.  Merge will already log the destruction
  # as a merge and orphan the log.
  self.autolog_events = [:created!, :updated!, :destroyed]

  include VersionedByCurrentUser

  after_save :award_version_contribution

  # Deliberately not overriding `current_user` to fall back to
  # User.admin: AbstractModel's generic contribution/logging hooks
  # check `respond_to?(:current_user)` and prefer it over the
  # record's `user_id` when present. A blanket fallback here would
  # misattribute those (e.g. a merge's destroy step re-fetches a
  # fresh instance with no current_user set, so the fallback would
  # credit the admin instead of the owner via `user_id`). The
  # version-attribution fallback is applied narrowly in
  # set_version_current_user below instead.
  def set_version_current_user
    return unless saved_version_changes?

    ver = self.class.versioned_class.where(
      self.class.versioned_foreign_key => id
    ).last
    ver&.update_column(:user_id, (current_user || User.admin)&.id)
  end

  # On save, calculate bounding box area for the `box_area` column, plus the
  # `center_lat` and `center_lng` values. If box_area is below a threshold, also
  # copy the values to the observation `location_lat` `location_lng` columns, or
  # null the obs values if not. This callback can handle API updates.
  def calculate_box_area_and_center
    return unless north_changed? || east_changed? ||
                  south_changed? || west_changed?

    self.box_area = calculate_area
    self.center_lat = calculate_lat
    self.center_lng = calculate_lng
    update_observation_center_columns
  end

  # Now that the box_area and center columns are set on this location, cache or
  # update the center columns of this location's observations.
  def update_observation_center_columns
    if box_area <= MO.obs_location_max_area
      observations.update_all(location_lat: center_lat,
                              location_lng: center_lng)
    else
      observations.update_all(location_lat: nil, location_lng: nil)
    end
  end

  # Can populate columns after migration, or be run as part of a recurring job.
  # Each statement covers the rows it would change, so the counts say what
  # was repaired. Unnarrowed, a nightly run rewrote 28,000 locations and
  # 660,000 observations to the values they already held.
  def self.update_box_area_and_center_columns
    loc_updated = missing_center_or_box_area.
                  update_all(update_center_and_area_sql)
    # give center points to associated observations
    obs_centered = Observation.in_box_of_max_area_needing_center.update_all(
      location_lat: Location[:center_lat],
      location_lng: Location[:center_lng]
    )
    # null center points where area is above the threshold
    obs_center_nulled = Observation.in_box_gt_max_area_with_center.update_all(
      location_lat: nil, location_lng: nil
    )
    [loc_updated, obs_centered, obs_center_nulled]
  end

  # Let attached observations update their cache if these fields changed.
  # Also touch updated_at to expire obs fragment caches
  def update_observation_cache
    return unless name_changed?

    Observation.where(location_id: id).update_all(
      { where: name, updated_at: Time.zone.now }
    )
  end

  ##############################################################################
  #
  #  :section: Lat/Long Stuff
  #
  ##############################################################################

  include Mappable::BoxMethods

  LXXXITUDE_REGEX = /^\s*
       (-?\d+(?:\.\d+)?) \s* (?:°|°|o|d|deg|,\s)? \s*
    (?: (?<![\d.]) (\d+(?:\.\d+)?) \s* (?:'|‘|’|′|′|m|min)? \s* )?
    (?: (?<![\d.]) (\d+(?:\.\d+)?) \s* (?:"|“|”|″|″|s|sec)? \s* )?
    ([NSEW]?)
  \s*$/x

  ALTITUDE_REGEX = /^\s*
    (-?\d+(?:.\d+)?) \s* (m\.?|ft\.?|['‘’′]*)
  \s*$/x

  # A comma between two digits is a decimal separator ("46,2345").
  # A comma followed by a space separates degrees from minutes ("46, 14").
  DECIMAL_COMMA = /(?<=\d),(?=\d)/
  PLAIN_DECIMAL = /\A\s*-?\d+(?:\.\d+)?\s*\z/

  COORDINATE_PARSERS = {
    north: [:parse_latitude, :runtime_lat_long_error],
    south: [:parse_latitude, :runtime_lat_long_error],
    east: [:parse_longitude, :runtime_lat_long_error],
    west: [:parse_longitude, :runtime_lat_long_error],
    high: [:parse_altitude, :runtime_altitude_error],
    low: [:parse_altitude, :runtime_altitude_error]
  }.freeze

  def self.decimal_point(value)
    value.to_s.gsub(DECIMAL_COMMA, ".")
  end

  # Shared logic between latitude and longitude
  def self.parse_lxxxitude(value, direction1, direction2, max_degrees)
    match = decimal_point(value).match(LXXXITUDE_REGEX)
    return unless match
    return unless lxxxitude_direction_valid?(match[4], direction1, direction2)

    val = lxxxitude_degrees(match)
    val = -val if match[4] == direction2
    val.round(4) if val.between?(-max_degrees, max_degrees)
  end

  def self.lxxxitude_direction_valid?(dir, direction1, direction2)
    dir.blank? || [direction1, direction2].member?(dir)
  end

  def self.lxxxitude_degrees(match)
    if match[1].to_f.positive?
      match[1].to_f + match[2].to_f / 60 + match[3].to_f / 3600
    else
      match[1].to_f - match[2].to_f / 60 - match[3].to_f / 3600
    end
  end

  # Convert latitude string to standard decimal form with 4 places of precision.
  # Returns nil if invalid.
  def self.parse_latitude(lat)
    parse_lxxxitude(lat, "N", "S", 90)
  end

  # Convert longitude string to standard decimal form w/4 places of precision.
  # Returns nil if invalid.
  def self.parse_longitude(long)
    parse_lxxxitude(long, "E", "W", 180)
  end

  # Check if a string contains a valid altitude, parse it, and convert it
  # to an integral number of meters.
  # Returns nil if invalid.
  def self.parse_altitude(alt)
    result = nil
    alt = decimal_point(alt)
    match = alt.match(ALTITUDE_REGEX)
    if match && alt.match(/ft|'/)
      result = (match[1].to_f * 0.3048).round
    elsif match
      result = match[1].to_f.round
    end
    result
  end

  def north=(val)
    write_coordinate(:north, val, :parse_latitude)
  end

  def south=(val)
    write_coordinate(:south, val, :parse_latitude)
  end

  def east=(val)
    write_coordinate(:east, val, :parse_longitude)
  end

  def west=(val)
    write_coordinate(:west, val, :parse_longitude)
  end

  def high=(val)
    write_coordinate(:high, val, :parse_altitude)
  end

  def low=(val)
    write_coordinate(:low, val, :parse_altitude)
  end

  # Useful if invalid lat/longs cause crash, e.g., in mapping code.
  # New: Ensure box has nonzero size or make_editable_map fails.
  def force_valid_lat_lngs!
    parse_lat_lngs!
    fix_zero_size_box! unless north > south
  end

  def found_here?(obs)
    return contains?(obs.lat, obs.lng) if obs.lat && obs.lng

    loc = obs.location
    return false unless loc

    # contains? is now a method of Mappable::BoxMethods
    contains?(loc.north, loc.west) && contains?(loc.south, loc.east)
  end

  # Returns a hash representing the location's bounding box
  def bounding_box
    attributes.symbolize_keys.slice(:north, :south, :west, :east)
  end

  ##############################################################################
  #
  #  :section: Name Stuff
  #
  ##############################################################################

  # Array of strings that mean "unknown" in the local language:
  #
  #   "unknown", "earth", "world", etc.
  #
  def self.names_for_unknown
    (official_unknown + :unknown_locations.l.split(/, */)).uniq
  end

  # Always includes the English words for "unknown", even in another
  # locale, so a hardcoded or long-ago-typed "Unknown" still matches.
  # Static data (en.txt's `unknown_locations` key) already loaded in
  # memory by I18n, just pinned to :en instead of the current
  # locale -- no DB round-trip, so nothing worth caching.
  def self.official_unknown
    I18n.t("#{MO.locale_namespace}.unknown_locations", locale: :en).
      split(/, */)
  end

  # Get an instance of the Location whose name means "unknown".
  def self.unknown
    raise("There is no \"unknown_location_name\" configured!") if
      MO.unknown_location_name.blank?

    Location.find_by(name: MO.unknown_location_name)
  end

  # Is this one of the names we recognize for the "unknown" location?
  def self.is_unknown?(name)
    name = name.to_s.strip_squeeze.downcase
    names_for_unknown.each do |unknown_name|
      return true if name == unknown_name.downcase
    end
    false
  end

  # Abbreviated description of the location for shorter query titles.
  # Just the location without locality, region, country
  def title_display_name
    name.split(", ").first
  end

  # Viewer-aware: `user` is who's *looking at* this name (nil => postal
  # default). Not the same viewer/actor concept as `current_user` below
  # (that's who's *editing* - see `display_name=`). Reads the persisted
  # `scientific_name` column directly rather than computing
  # `Location.user_format(user, name)` - `scientific_name` isn't
  # guaranteed to be an exact `reverse_name(name)` round-trip (legacy
  # data), and `order_locations_by_name` sorts by the real column, so
  # display and sort order need to agree.
  def display_name(user = nil)
    user&.location_format == "scientific" ? scientific_name : name
  end

  # `current_user` (the acting/editing user - see VersionedByCurrentUser,
  # set by the caller before assignment, same as attribution) decides
  # which raw column the incoming string represents. Can't take an
  # explicit second argument through plain `=` syntax the way the
  # getter does.
  def display_name=(val)
    if current_user&.location_format == "scientific"
      self.name = Location.reverse_name(val)
      self.scientific_name = val
    else
      self.name = val
      self.scientific_name = Location.reverse_name(val)
    end
  end

  # Plain text version of +display_name+.
  def text_name(user = nil)
    display_name(user).t.html_to_ascii
  end

  # Alias for +display_name+ for compatibility with Name and other models.
  def format_name(user = nil)
    display_name(user)
  end

  def textile_name(user = nil)
    display_name(user)
  end

  # Same as +text_name+ but with id tacked on.
  def unique_text_name(user = nil)
    string_with_id(text_name(user))
  end

  # Same as +format_name+ but with id tacked on.
  def unique_format_name(user = nil)
    string_with_id(format_name(user))
  end

  # Strip out special characters, punctuation, and small words from a name.
  # This is supposed to make it easier to search for a name if you don't know
  # how it is worded.  I'm not so sure anymore...
  #
  #   pattern = Location.clean_name(pattern)
  #   locs = Location.find_all(
  #     :conditions => ['name LIKE "%?%"', pattern]
  #   )
  #
  def self.clean_name(str, leave_stars = false)
    str = str.to_ascii
    if leave_stars
      str.gsub!(/[^\w*]+/, " ")
      str.gsub!(/ +\*/, "*")
      str.gsub!(/\* +/, "*")
    else
      str.gsub!(/\W+/, " ")
    end
    str.strip_squeeze.downcase
  end

  # Cleans up a place_name (per Observation) and applies `user`'s
  # location_format (nil => postal default).
  def self.normalize_place_name(place_name, user = nil)
    place_name = place_name&.strip_squeeze
    if user&.location_format == "scientific"
      reverse_name(place_name)
    else
      place_name
    end
  end

  # Returns any existing location that matches place_name
  def self.place_name_to_location(place_name, user = nil)
    find_by_name(normalize_place_name(place_name, user))
  end

  # Takes a location string splits on commas, reverses the order,
  # and joins it back together
  # E.g., "New York, USA" => "USA, New York"
  # Used to support the "scientific" location format.
  def self.reverse_name(name)
    name&.split(/,\s*/)&.reverse&.join(", ")
  end

  # Reverse a name string which might contain "*" wildcards.  Note that the
  # "*" swaps front to back on some words but not all.  Just the ones at the
  # beginning and end of the string.
  #
  #   "*California, USA"          → "USA, California*"
  #   "*, Smokies, * Co., *, USA" → "USA, *, * Co., Smokies, *"
  #
  def self.reverse_name_with_wildcards(name)
    name2 = name.to_s.dup
    left  = "*" if name2.sub!(/^\*/, "")
    right = "*" if name2.sub!(/\*$/, "")
    "#{right}#{reverse_name(name2)}#{left}"
  end

  # Reverse given name if required in order to make country last.
  def self.reverse_name_if_necessary(name)
    last_part = name.split(/,\s*/).last
    understood_country?(last_part) ? name : reverse_name(name)
  end

  # Looks for a matching location using either location order just to be sure
  def self.find_by_name_or_reverse_name(name)
    Location.where(name: name).
      or(Location.where(scientific_name: name)).first
  end

  def self.user_format(user, name)
    if user && (user.location_format == "scientific")
      Location.reverse_name(name)
    else
      name
    end
  end

  def self.load_param_hash(file)
    File.open(file, "r:utf-8") do |fh|
      YAML.load(fh)
    end
  end

  UNDERSTOOD_CONTINENTS = load_param_hash(MO.location_continents_file)
  UNDERSTOOD_COUNTRIES = load_param_hash(MO.location_countries_file)
  UNDERSTOOD_STATES    = load_param_hash(MO.location_states_file)
  OK_PREFIXES          = load_param_hash(MO.location_prefixes_file)
  BAD_TERMS            = load_param_hash(MO.location_bad_terms_file)
  BAD_CHARS            = "({[;:|]})"

  def self.understood_continents
    UNDERSTOOD_CONTINENTS
  end

  def self.understood_countries
    UNDERSTOOD_COUNTRIES
  end

  def self.understood_states(country)
    UNDERSTOOD_STATES[country]
  end

  # Returns a member of understood_places if the candidate is either a member
  # or if the candidate stripped of all the OK_PREFIXES is a member.  Otherwise
  # it returns nil.
  def self.understood_with_prefixes(candidate, understood_places)
    return candidate if understood_places.member?(candidate)

    tokens = candidate.to_s.split
    count = 0
    tokens.each do |s|
      if OK_PREFIXES.member?(s)
        count += 1
      else
        trimmed = tokens[count..].join(" ")
        return trimmed if understood_places.member?(trimmed)
      end
    end
    nil
  end

  def self.has_known_states?(a_country)
    UNDERSTOOD_STATES.member?(a_country)
  end

  def self.understood_state?(candidate, a_country)
    understood_with_prefixes(candidate, UNDERSTOOD_STATES[a_country])
  end

  def self.understood_country?(candidate)
    understood_with_prefixes(candidate, UNDERSTOOD_COUNTRIES)
  end

  def self.understood_continent?(candidate)
    UNDERSTOOD_CONTINENTS.key?(candidate)
  end

  def self.countries_in_continent(a_continent)
    UNDERSTOOD_CONTINENTS[a_continent]
  end

  def self.location_name_cache
    Rails.cache.fetch(:location_names, expires_in: 15.minutes) do
      (Location.pluck(:name) + Observation.pluck(:where) +
       SpeciesList.pluck(:where)).compact.uniq
    end
  end

  # Check if a given place name (postal order) already exists,
  # defined as a Location or undefined as a saved `where` string.
  def self.location_name_exists?(name)
    return false unless name

    location_name_cache.member?(name)
  end

  # Decide if the given name is dubious for any reason
  def self.dubious_name?(name, provide_reasons = false, check_db = true)
    reasons = []
    unless check_db && location_name_exists?(name)
      reasons += check_for_empty_name(name)
      reasons += check_for_dubious_commas(name)
      reasons += check_for_bad_country_or_state(name)
      reasons += check_for_bad_terms(name)
      reasons += check_for_bad_chars(name)
    end
    provide_reasons ? reasons : reasons.any?
  end

  # Reasons the given `place_name` looks "dubious" for the given user
  # (typos, mismatched country, etc.) -- returns an array of reasons.
  # Empty array means the name is clean; non-empty means the form
  # should re-render and ask the user to confirm.
  #
  # `approved:` is the value of the `approved_where` form field the
  # user submitted to skip this check after confirming. When non-nil
  # and equal to `place_name`, returns `[]` immediately.
  def self.dubious_reasons_for(user:, place_name:, approved: nil)
    return [] if !approved.nil? && place_name == approved

    db_name = user_format(user, place_name)
    dubious_name?(db_name, true) || []
  end

  # Each check_* method below returns an Array of [tag, args] pairs
  # (unresolved) rather than resolved strings -- the two consumers
  # (Components::Form::LocationFeedback, API2::Helpers#make_sure_
  # location_isnt_dubious!) need different final forms (HTML-safe
  # per-line text vs. a joined API error message), so resolution via
  # `tag.t(**args)` happens at each consumer instead of here (#4901).
  def self.check_for_empty_name(name)
    return [] if name.present?

    [[:location_dubious_empty, {}]]
  end

  def self.check_for_dubious_commas(name)
    return [] unless comma_test(name)

    [[:location_dubious_commas, {}]]
  end

  def self.check_for_bad_country_or_state(name)
    return [] if name.blank?

    this_country = country(name)
    this_state = state(name)
    real_country = understood_country?(this_country)
    check_country_validity(real_country, this_country) +
      check_state_validity(real_country, this_country, this_state)
  end

  def self.check_country_validity(real_country, this_country)
    return [] if real_country

    [[:location_dubious_unknown_country, { country: this_country }]]
  end

  def self.check_state_validity(real_country, this_country, this_state)
    if real_country && has_known_states?(real_country)
      check_known_state_validity(real_country, this_country, this_state)
    elsif this_state && understood_country?(this_state)
      [[:location_dubious_redundant_state,
        { country: real_country, state: this_state }]]
    else
      []
    end
  end

  # Accepts "Western Mexico" as a valid country modified by "Western",
  # but complains about "Western Australia" bare (ambiguous state/country).
  def self.check_known_state_validity(real_country, this_country, this_state)
    if this_state
      return [] unless understood_state?(this_state, real_country).nil?

      [[:location_dubious_unknown_state,
        { country: real_country, state: this_state }]]
    elsif this_country != real_country &&
          understood_state?(this_country, real_country)
      [[:location_dubious_ambiguous_country, { country: this_country }]]
    else
      []
    end
  end

  def self.check_for_bad_terms(name)
    reasons = []
    return [] if name.blank?

    BAD_TERMS.each_key do |key|
      next unless name.index(key)

      reasons << [:location_dubious_bad_term,
                  { bad: key, good: BAD_TERMS[key] }]
    end
    reasons
  end

  def self.check_for_bad_chars(name)
    reasons = []
    return [] if name.blank?

    # For some reason BAD_CHARS.chars.each doesn't work
    count = 0
    while (c = BAD_CHARS[count])
      reasons << [:location_dubious_bad_char, { char: c }] if name.index(c)
      count += 1
    end
    reasons
  end

  def self.comma_test(name)
    return if name.blank?

    tokens = name.split(",").map(&:strip)
    tokens.delete("")
    name != tokens.join(", ")
  end

  def self.country(name)
    result = name.split(",")[-1]
    result = result.strip if result
    result
  end

  def self.state(name)
    result = name.split(",")[-2]
    result = result.strip if result
    result
  end

  def self.find_by_name_with_wildcards(str)
    find_using_wildcards("name", str)
  end

  def self.find_by_scientific_name_with_wildcards(str)
    find_using_wildcards("name", reverse_name_with_wildcards(str))
  end

  ##############################################################################
  #
  #  :section: Merging
  #
  ##############################################################################

  # Is it safe to merge this Location with another?  If any information will
  # get lost we return false.  In practice only if it has Observations.
  def mergable?
    observations.empty?
  end

  # Can this location be destroyed? Only if it has no associations that would
  # be orphaned. Associations with dependent: :destroy are fine (comments,
  # interests, project_aliases).
  def destroyable?
    observations.empty? &&
      projects.empty? &&
      species_lists.empty? &&
      herbaria.empty? &&
      users.empty? &&
      descriptions.empty?
  end

  # Locations are a shared resource: any logged-in user can edit one.
  # (LocationsController#edit/#update only requires login. Destroy is
  # still owner/admin-only — see can_destroy_location?.)
  def can_edit?(user)
    return false unless user

    true
  end

  # Merge all the stuff that refers to +old_loc+ into +self+.  No changes are
  # made to +self+; +old_loc+ is destroyed; all the things that referred to
  # +old_loc+ are updated and saved.
  def merge(user, old_loc, _log = true)
    return if old_loc == self

    move_observations(old_loc)
    move_location_associations(old_loc)
    move_interests_and_aliases(old_loc)
    add_note(explain_merge(old_loc))
    update_location_descriptions(old_loc)
    log_and_destroy_location(user, old_loc)
  end

  ##############################################################################
  #
  #  :section: Callbacks
  #
  ##############################################################################

  # This is called after saving potential changes to a Location.  It will
  # determine if the changes are important enough to notify people, and do so.
  def notify_users
    return unless saved_version_changes?

    sender = current_user
    recipients = notification_recipients
    send_location_change_emails(sender,
                                finalize_recipients!(recipients, sender))
  end

  # Must run before save: once VersionedByCurrentUser's after_save hook
  # writes the new version's user_id, this same query would self-match
  # and always return false. Mirrors Name::Resolve#new_version_for_user?.
  def remember_first_version_for_current_user
    @first_version_for_current_user = Location::Version.where(
      location_id: id, user_id: (current_user || User.admin)&.id
    ).none?
  end

  def award_version_contribution
    return unless saved_version_changes? && @first_version_for_current_user

    ver = Location::Version.where(location_id: id).last
    return if ver.version == 1

    UserStats.update_contribution(:add, :location_versions,
                                  (current_user || User.admin)&.id)
  end

  private

  # Change Observations whose GPS box falls outside this Location's new box to
  # the smallest Location containing that GPS box.
  def relocate_observations_outside_box
    return unless box_shrunk?

    observations.where.not(lat: nil).where.not(lng: nil).find_each do |obs|
      box = gps_box(obs)
      next if box.nil?

      containers = Location.contains_box(**box)
      next if containers.exists?(id)

      container = containers.order(:box_area).first

      # Observation stays put if no Location contains the new box.
      # Possible in production, where Earth is 89, −89, 179, −179,
      # so it's not a guaranteed fallback. Edge cases:
      # GPS closer to a pole or 180;
      # Location's margin box crosses pole or 180.
      next if container.blank?

      obs.location = container
      obs.save
    end
  end

  # The GPS point; for a reflection, iNat's public point widened by half its
  # public margin of error on each side, matching Inat::Obs#location.
  # Nil for a hidden reflection with no public GPS, whose lat/lng may be
  # the private point.
  def gps_box(obs)
    gps = obs.public_gps
    return if gps.nil? && obs.reflection? && obs.gps_hidden

    gps ||= { lat: obs.lat.to_f, lng: obs.lng.to_f, margin_m: 0 }
    gps => { lat:, lng:, margin_m: }
    d_lat = margin_m / 2 / 1000 / KM_PER_DEGREE
    d_lng = [d_lat / Math.cos(lat * Math::PI / 180), 180].min
    { north: [lat + d_lat, 90].min, south: [lat - d_lat, -90].max,
      east: wrap_lng(lng + d_lng), west: wrap_lng(lng - d_lng) }
  end

  def wrap_lng(lng)
    ((lng + 180) % 360) - 180
  end

  # Does the new box not contain the old one?
  def box_shrunk?
    return false unless saved_change_to_north? || saved_change_to_south? ||
                        saved_change_to_east? || saved_change_to_west?

    old_box = { north: north_before_last_save, south: south_before_last_save,
                east: east_before_last_save, west: west_before_last_save }
    !Location.contains_box(**old_box).exists?(id)
  end

  def move_observations(old_loc)
    old_loc.observations.each do |obs|
      obs.location = self
      obs.save
    end
  end

  def move_location_associations(old_loc)
    [Herbarium, Project, SpeciesList, User].each do |klass|
      klass.where(location_id: old_loc.id).find_each do |obj|
        obj.update_attribute(:location, self)
      end
    end
  end

  def move_interests_and_aliases(old_loc)
    [Interest, ProjectAlias].each do |klass|
      klass.where(target_type: "Location",
                  target_id: old_loc.id).find_each do |obj|
        obj.target = self
        obj.save
      end
    end
  end

  def log_and_destroy_location(user, old_loc)
    old_loc.rss_log&.orphan(user, old_loc.name, :log_location_merged,
                            this: old_loc.name, that: name)
    # Persist the disassociation so the refetched record below doesn't
    # re-attach the now-orphaned rss_log and double-log the destroy.
    Location.where(id: old_loc.id).update_all(rss_log_id: nil)
    remove_old_location_versions(old_loc)
    # Refetch as a fresh (non-strict_loading) record so the destroy
    # cascade reads stable associations rather than the stale loaded
    # collections (e.g. project_aliases were reassigned in
    # `move_interests_and_aliases` but the preloaded collection on
    # `old_loc` still references them). current_user doesn't carry
    # over from `old_loc` - it's a different instance.
    fresh = Location.find(old_loc.id)
    fresh.current_user = user
    fresh.destroy
  end

  def remove_old_location_versions(old_loc)
    editors = []
    old_loc.versions.each do |ver|
      editors << ver.user_id
      ver.destroy
    end
    editors.delete(old_loc.user_id)
    editors.uniq.each do |user_id|
      UserStats.update_contribution(:del, :location_versions, user_id)
    end
  end

  def explain_merge(old_loc)
    # Intentionally not translated
    <<~EXPLANATION.tr("\n", " ")
      [admin - #{Time.zone.now}]: Merged with #{old_loc.name}
      (was Location ##{old_loc.id}):
      North: #{old_loc.north}, South: #{old_loc.south},
      West: #{old_loc.west}, East: #{old_loc.east}
    EXPLANATION
  end

  def update_location_descriptions(old_loc)
    merge_primary_descriptions(old_loc)
    self.description ||= old_loc.description
    move_remaining_descriptions(old_loc)
  end

  # A conflict (both sides have a non-blank value for the same note
  # field) is left alone -- old_loc's description survives the
  # location merge as a secondary description (see
  # `move_remaining_descriptions`) for manual resolution via the
  # descriptions/merges UI, same as a controller-driven description
  # merge (Descriptions::Merges#perform_merge) would leave it.
  def merge_primary_descriptions(old_loc)
    return unless description && old_loc.description
    return unless description.source_type == "public"
    return unless old_loc.description.source_type == "public"
    return unless description.mergeable_notes?(old_loc.description)

    description.merge_notes_from(old_loc.description)
    old_loc.description.destroy
  end

  def move_remaining_descriptions(old_loc)
    old_loc.descriptions.each do |desc|
      desc.location_id = id
      desc.save
    end
  end

  def parse_lat_lngs!
    self.north = Location.parse_latitude(north) || 45
    self.south = Location.parse_latitude(south) || -45
    self.east = Location.parse_longitude(east) || 90
    self.west = Location.parse_longitude(west) || -90
  end

  def fix_zero_size_box!
    center_lat = (north + south) / 2
    center_lon = (east + west) / 2
    self.north = center_lat + MO.box_epsilon
    self.south = center_lat - MO.box_epsilon
    self.east = center_lon + MO.box_epsilon
    self.west = center_lon - MO.box_epsilon
  end

  def notification_recipients
    recipients = []
    collect_role_recipients(
      [[descriptions.map(&:admins), ROLE_PREFS[:admin]],
       [descriptions.map(&:authors), ROLE_PREFS[:author]],
       [descriptions.map(&:editors), ROLE_PREFS[:editor]]],
      recipients
    )
    Interest.update_recipients!(interests, recipients)
  end

  # Calculate versions now while saved_changes? is still accurate.
  def send_location_change_emails(sender, recipients)
    old_loc_ver = saved_changes? ? version - 1 : version
    desc = description
    recipients.each do |receiver|
      LocationChangeMailer.build(
        sender:, receiver:, location: self, old_loc_ver:,
        new_loc_ver: version, description: desc,
        old_desc_ver: desc&.version, new_desc_ver: desc&.version
      ).deliver_later
    end
  end

  ##############################################################################

  protected

  validate :check_requirements
  def check_requirements
    validate_coordinate_text
    check_hidden
    validate_latitude
    validate_longitude
    validate_elevation
    validate_user
    validate_name
    validate_scientific_name
  end

  def check_hidden
    return unless hidden

    self.north = north.ceil(1)
    self.south = south.floor(1)
    self.east = east.ceil(1)
    self.west = west.floor(1)
  end

  # A plain decimal keeps its full precision; the parsers round to 4
  # places, and many stored boxes have more. A string no parser accepts
  # is stored as typed so validation can reject it; the decimal column
  # alone would read it as its leading number ("46;2" as 46).
  def write_coordinate(attr, val, parser)
    self[attr] = coordinate_value(val, parser)
  end

  def coordinate_value(val, parser)
    return val unless val.is_a?(String)

    decimal = Location.decimal_point(val)
    return decimal if decimal.match?(PLAIN_DECIMAL)

    Location.send(parser, val) || val
  end

  # Runs before check_hidden, which overwrites the text the user typed.
  def validate_coordinate_text
    COORDINATE_PARSERS.each do |attr, (_parser, error)|
      raw = read_attribute_before_type_cast(attr)
      next unless raw.is_a?(String) && raw.present?
      next if raw.match?(PLAIN_DECIMAL)

      errors.add(attr, error)
    end
  end

  def validate_latitude
    if !north || north > 90
      errors.add(:north, :validate_location_north_too_high)
    end
    if !south || south < -90
      errors.add(:south, :validate_location_south_too_low)
    end
    return unless north && south && north < south

    errors.add(:north, :validate_location_north_less_than_south)
  end

  def validate_longitude
    if !east || east < -180 || east > 180
      errors.add(:east, :validate_location_east_out_of_bounds)
    end
    return unless !west || west < -180 || west > 180

    errors.add(:west, :validate_location_west_out_of_bounds)
  end

  def validate_elevation
    return unless high && low && high < low

    errors.add(:high, :validate_location_high_less_than_low)
  end

  def validate_user
    return if user || current_user

    errors.add(:user, :validate_location_user_missing)
  end

  def derive_missing_name_field
    if name.present? && scientific_name.blank?
      self.scientific_name = Location.reverse_name(name)
    elsif scientific_name.present? && name.blank?
      self.name = Location.reverse_name(scientific_name)
    end
  end

  def validate_name
    if name.to_s.size > 1024
      errors.add(:name, :validate_location_name_too_long)
    elsif name.to_s.empty?
      errors.add(:name, :validate_missing, field: :name)
    end
  end

  def validate_scientific_name
    if scientific_name.to_s.size > 1024
      errors.add(:scientific_name, :validate_too_long,
                 field: :scientific_name, max: 1024)
    elsif scientific_name.to_s.empty?
      errors.add(:scientific_name, :validate_missing,
                 field: :scientific_name)
    end
  end
end
