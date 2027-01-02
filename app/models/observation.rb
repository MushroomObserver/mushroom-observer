# frozen_string_literal: true

#  = Observation Model
#
#  An Observation is a mushroom seen at a certain Location and time, as
#  recorded by a User.  This is at the core of the site.  It can have any
#  number of Image's, Naming's, Comment's, Interest's.
#
#  == Voting
#
#  Voting is still in a state of flux.  At the moment User's create Naming's
#  and other User's Vote on them.  We combine the Vote's for each Naming, cache
#  the Vote for each Naming in the Naming.  However no Naming necessarily wins
#  -- instead Vote's are tallied for each Synonym (see calc_consensus for full
#  details).  Thus the accepted Name of the winning Synonym is cached in the
#  Observation along with its winning Vote score.
#
#  == Location
#
#  An Observation can belong to either a defined Location (+location+, a
#  Location instance) or an undefined one (+where+, just a String), and even
#  occasionally both (see below).  To make this a little easier, you can refer
#  to +place_name+ instead, which returns the name of whichever is present.
#
#  *NOTE*: We were clearly having trouble making up our mind whether or not to
#  set +where+ when +location+ was present.  The only safe heuristic is to use
#  +location+ if it's present, then fall back on +where+ -- +where+ may or may
#  not be set (or even accurate?) if +location+ is present.
#
#  *NOTE*: If a mushroom is seen at a mushroom fair or an herbarium, we don't
#  necessarily know where the mushroom actually grew.  In this case, we enter
#  the mushroom fair / herbarium as the +place_name+ and set the special flag
#  +is_collection_location+ to false.
#
#  == Attributes
#
#  id::                     Locally unique numerical id, starting at 1.
#  created_at::             Date/time it was first created.
#  updated_at::             Date/time it was last updated.
#  user_id::                User that created it.
#  when::                   Date it was seen.
#  where::                  Where it was seen (just a String).
#  location::               Where it was seen (Location).
#  lat::                    Exact latitude of location.
#  lng::                    Exact longitude of location.
#  alt::                    Exact altitude of location. (meters)
#  is_collection_location:: Is this where it was growing?
#  gps_hidden::             Hide exact lat/lng?
#  name::                   Consensus Name (never deprecated, never nil).
#  vote_cache::             Cache Vote score for the winning Name.
#  thumb_image::            Image to use as thumbnail (if any).
#  specimen::               Does User have a specimen available?
#  notes::                  Arbitrary text supplied by User and serialized.
#  placeholder::            Minimal counterpart ("skeleton") of unlicensed
#                           iNat obs.
#  skeleton_omissions::     What the MO skeleton omitted from the iNat obs
#  num_views::              Number of times it has been viewed.
#  last_view::              Last time it was viewed.
#  log_updated_at::         Cache of RssLogs.updated_at, for speedier index
#  collector::              Display string for who collected the specimen.
#  collector_user_id::      FK to the User who collected it, when known.
#  inat_id::                iNaturalist id (deprecated; the import provenance
#                           now lives on an import ExternalLink, #4299)
#
#  ==== "Fake" attributes
#  place_name::             Wrapper on top of +where+ and +location+.
#                           Handles location_format.
#
#  == Class methods
#
#  recent_by_user::         Find last Observation by given User (+ eager-loads).
#  define_a_location::      Update any observations using the old "where" name.
#  touch_when_logging::     Override of AbstractModel's hook when updating log
#  ---
#  no_notes::               value of observation.notes if there are no notes
#  no_notes_persisted::     no_notes persisted in the db
#  other_notes_key::        key used for general Observation notes
#  other_notes_part::       other_notes_key as a String
#  notes_part_id::          id of textarea for a Notes heading
#  notes_area_id_prefix     prefix for id of textarea for a Notes heading
#  export_formatted::       notes (or any hash) to string with marked up
#                           captions (keys)
#  show_formatted::         notes (or any hash) to string with plain
#                           captions (keys)
#
#  ==== Scopes
#
#  created_at("yyyy-mm-dd", "yyyy-mm-dd")
#  updated_at("yyyy-mm-dd", "yyyy-mm-dd")
#  found_on("yyyymmdd")
#  found_after("yyyymmdd")
#  found_before("yyyymmdd")
#  found_between(start, end)
#  names(name)
#  names_like(string)
#  has_name
#  by_user(user)
#  has_location
#  locations(location)
#  region(where)
#  in_box(north:, south:, east:, west:) geoloc is in the box
#  not_in_box(north:, south:, east:, west:) geoloc is outside the box
#  is_collection_location
#  has_images
#  has_notes
#  has_notes_field(field)
#  notes_has(note)
#  has_specimen
#  has_sequences
#  confidence (min %, max %)
#  has_comments
#  comments_has(summary)
#  projects(project)
#  herbaria(herbaria)
#  species_lists(species_list)
#  project_lists(project)
#
#  == Instance methods
#
#  comments::               List of Comment's attached to this Observation.
#  images_sorted::          List of Images attached, sorted thumb_img first.
#  interests::              List of Interest's attached to this Observation.
#  sequences::              List of Sequences which belong to this Observation.
#  species_lists::          List of SpeciesList's that contain this Observation.
#  other_notes_key::        key used for general Observation notes
#  other_notes_part::       other_notes_key as a String
#  notes_part_id::          id of textarea for a Notes heading
#  notes_part_value::       value for textarea for a Notes heading
#  form_notes_parts::       note parts to display in create & edit form
#  notes_normalized_key::   key (of the notes parts array)
#  notes_export_formatted:: notes to string with marked up captions (keys)
#  notes_show_formatted::   notes to string with plain captions (keys)
#
#  ==== Name Formats #  text_name::              Plain text.
#  format_name::            Textilized. (uses name.observation_name)
#  unique_text_name::       Plain text, with id added to make unique.
#  unique_format_name::     Textilized, with id added to make unique.
#
#  ==== Namings and Votes
#  dump_votes::             Dump all the Naming and Vote info as known by this
#                           Observation and its associations.
#
#  ==== Images
#  images::                 List of Image's attached to this Observation.
#  add_image::              Attach an Image.
#  remove_image::           Remove an Image.
#
#  ==== Projects
#  can_edit?::              Check if user has permission to edit this obs.
#
#  ==== Callbacks
#  add_spl_callback::           After add: update contribution.
#  remove_spl_callback::        After remove: update contribution.
#  notify_species_lists::       Before destroy: log destruction on spls.
#  destroy_dependents::         After destroy: destroy Naming's.
#  notify_users_after_change::  After save: call notify_users (if important).
#  notify_users_before_destroy:: Before destroy: call notify_users.
#  notify_users::               After save/destroy/image: send email.
#  announce_consensus_change::  After consensus changes: send email.
#
class Observation < AbstractModel # rubocop:disable Metrics/ClassLength
  include HasPlaceName
  include Interested

  # Transient flag: when set, the before_create default that copies the
  # entering user into `collector` is skipped. Field-slip-originated
  # observations set this so a foray recorder is never auto-claimed as
  # the collector (the collector is written on the physical slip). See
  # build_observation and default_collector_to_creator.
  attr_accessor :skip_collector_default
  # Where a collector being saved came from, for the collected
  # Participant link (an ObservationParticipant source); :entered if unset.
  attr_accessor :collector_source
  # The Participant picked from the collector autocompleter.
  attr_accessor :collector_participant_id
  # Set by the Observation form: a Collector or ID By name no
  # Participant claims gets a new Participant.
  attr_accessor :form_creates_participants
  # Set while ParticipantSync rebuilds the collector from the links.
  attr_accessor :syncing_participants

  include Scopes

  belongs_to :thumb_image, class_name: "Image",
                           inverse_of: :thumb_glossary_terms
  belongs_to :name # (used to cache consensus name)
  belongs_to :location
  belongs_to :rss_log
  belongs_to :user
  # The MO user who collected the specimen, when that identity is known.
  # Distinct from `user` (who entered the record). Null for imports until
  # the identity is claimed (#4217) and for legacy native obs. See #4211.
  belongs_to :collector_user, class_name: "User", optional: true
  has_many :observation_participants, dependent: :destroy
  has_many :participants, through: :observation_participants
  belongs_to :inat_import, optional: true

  # Has to go before "has many interests" or interests will be destroyed
  # before it has a chance to notify the interested users of the destruction.
  before_destroy :notify_users_before_destroy

  has_many :votes
  has_many :comments,  as: :target, dependent: :destroy, inverse_of: :target
  has_many :interests, as: :target, dependent: :destroy, inverse_of: :target
  has_many :sequences, dependent: :destroy
  has_many :external_links, as: :target, dependent: :destroy

  # DO NOT use :dependent => :destroy -- this causes it to recalc the
  # consensus several times and send bogus emails!!
  #
  # Order by id (creation order): consensus tie-breaking and dump_votes
  # read this association in order, so it must be deterministic and not
  # left to whichever index MySQL picks. The (observation_id, user_id,
  # name_id) unique index (#5186) otherwise sorts these rows by user.
  has_many :namings, -> { order(:id) }, inverse_of: :observation

  has_many :observation_images, dependent: :destroy
  has_many :images, through: :observation_images

  has_many :project_observations, dependent: :destroy
  has_many :projects, through: :project_observations

  has_many :project_excluded_observations, dependent: :destroy

  has_many :species_list_observations, dependent: :destroy
  has_many :species_lists, through: :species_list_observations,
                           after_add: :add_spl_callback,
                           before_remove: :remove_spl_callback

  has_many :observation_collection_numbers, dependent: :destroy
  has_many :collection_numbers, through: :observation_collection_numbers
  belongs_to :occurrence, optional: true

  # Field slip reached through occurrence (no longer a direct FK)
  def field_slip
    occurrence&.field_slip
  end

  def field_slip_id
    occurrence&.field_slip_id
  end

  # Backward-compatible writer: creates/reuses an occurrence to
  # link this observation to the given field slip. Detaching is done
  # by clearing the occurrence, so nil is a no-op here.
  def field_slip=(slip)
    return if slip.nil?

    self.occurrence = slip.occurrence ||
                      adopt_slip_onto_occurrence(slip) ||
                      Occurrence.create!(user: user || current_user,
                                         primary_observation: self,
                                         field_slip: slip)
  end

  has_many :observation_herbarium_records, dependent: :destroy
  has_many :herbarium_records, through: :observation_herbarium_records

  has_many :observation_views, dependent: :destroy
  has_many :viewers, class_name: "User",
                     through: :observation_views,
                     source: :user

  # rubocop:disable Rails/ActiveRecordCallbacksOrder
  # else Rubocop says: "before_save is supposed to appear before before_destroy"
  # because a before_destroy must precede the has_many's
  before_save :cache_content_filter_data
  before_save :prefer_minimum_bounding_box_to_earth
  before_save :set_gps_dubious
  before_save :reconcile_collector_user
  before_save :ensure_thumb_image_present
  before_create :default_collector_to_creator

  # rubocop:enable Rails/ActiveRecordCallbacksOrder
  after_update :notify_users_after_change
  after_update :update_occurrence_specimen_cache
  after_update :cleanup_abandoned_occurrence
  # And about a data field filled in or the location changing (#5878).
  after_update lambda { |obs|
    next unless ProjectAlert::Collector.current

    ProjectAlert::Collector.touch_edits(obs,
                                        ProjectAlert::Edits.of_update(obs))
  }
  before_destroy :destroy_orphaned_collection_numbers
  before_destroy :notify_species_lists
  after_destroy :destroy_dependents
  after_destroy :cleanup_occurrence
  after_save :sync_collected_participants
  after_save :apply_occurrence_collector_rules
  after_save :sync_identified_participants
  after_commit :flush_observation_change_emails, on: [:create, :update]
  # A project watching this name in this place hears about it when the
  # action that made it finishes (#5721).
  after_create_commit lambda { |obs|
    ProjectAlert::Collector.touch(obs, obs, created: true)
    ProjectAlert::Collector.consider_for_adding(obs)
  }

  # What decides whether a project matches an Observation: its name,
  # its date, and where it is. See Observation::Scopes'
  # project_candidates.
  MATCHING_ATTRIBUTES = %w[name_id when location_id lat lng].freeze

  # An edit that brings an Observation into what a project matches
  # offers it the same way a new one does, to a project adding
  # automatically. The digests hear nothing: an edit is not an
  # arrival (#5853).
  after_update_commit lambda { |obs|
    next unless obs.saved_changes.keys.intersect?(MATCHING_ATTRIBUTES)

    ProjectAlert::Collector.consider_for_adding(obs)
  }

  # A foray Observation citing an iNat number joins the record's
  # import copy, whether the number or the field slip came second.
  after_commit :link_inat_citations, on: [:create, :update]

  # Automatically (but silently) log destruction.
  self.autolog_events = [:destroyed]

  SEARCHABLE_FIELDS = [
    :where, :text_name, :notes
  ].freeze

  # Eager-load tree every `Components::Grid::Box` render reaches
  # into. Shared by observations#index, field_slips show/index,
  # collection_numbers#show, herbarium_records#show, rss_logs#index,
  # sequences#new/edit, projects/updates#index, and the identify
  # queue.
  #
  # The /obs/ form is the shareable one: logged-out visitors get a
  # 403 on /:id and /observations/:id (the spider block allows only
  # this form), so every URL that leaves the site must use it.
  def self.show_url(id)
    "#{MO.http_domain}/obs/#{id}"
  end

  def self.grid_box_includes
    [{ thumb_image: [:image_votes, :license, :projects, :user] },
     :collector_user,
     { external_links: :external_site }, :location, :name,
     { namings: :votes },
     { occurrence: :observations }, :projects, :rss_log, :user]
  end

  # Subtree consumed by `Observation.show_includes`. The
  # `Descriptions::List#visible?` path reads each description's
  # `.user`, so `name: { descriptions: :user }` avoids N+1 per
  # description on the show page. The `observation_images: :image`
  # polymorphic preload skips the `images.delete` cascade query.
  def self.show_includes_tree
    [:collector_user,
     { collection_numbers: :user },
     { comments: Comment.index_includes_tree },
     { external_links: { external_site: { project: :user_group } } },
     { herbarium_records: [{ herbarium: :curators }, :user] },
     { images: [:image_votes, :license, :projects, :user] },
     { interests: :user },
     :location,
     { name: [{ synonym: :names }, { descriptions: :user },
              :interests, :description] },
     { namings: Naming.index_includes_tree },
     { observation_images: :image },
     :observation_collection_numbers,
     :observation_herbarium_records,
     :observation_views,
     :project_observations,
     :species_list_observations,
     # Members' sequences: the Specimen panel lists the whole
     # occurrence's sequences (they describe the shared specimen).
     { occurrence: [:field_slip, { observations: { sequences: :user } }] },
     { projects: [{ admin_group: :users }, :image] },
     :rss_log,
     { sequences: :user },
     { species_lists: [:location, :projects, :user] },
     :thumb_image,
     :user]
  end

  # Only the field-slip flow builds observations this way, so the
  # collector default-to-creator is always skipped: a foray recorder is
  # never auto-claimed as collector. The caller assigns the resolved
  # field-slip collector to the column afterward; a blank one stays blank
  # (suppressed on the show page). See #4211.
  def self.build_observation(location, name, notes, date, user)
    return nil unless location

    name ||= Name.find_by(text_name: "Fungi")
    now = Time.zone.now
    obs = new({ created_at: now, updated_at: now, source: "mo_website",
                when: date, user:, location:, name:, notes:,
                skip_collector_default: true })
    return nil unless obs

    obs.current_user = user

    obs.log(:log_observation_created, user: user)
    naming = Naming.user_construct({ name: }, obs, user)
    naming.save!
    naming.votes.create!(
      user:,
      observation: obs,
      value: Vote.maximum_vote,
      favorite: true
    )
    Observation::NamingConsensus.new(obs).calc_consensus(user)
    obs
  end

  # Normalize a resolved collector (User, free-text String, or nil) into
  # the column attributes. A User sets both the display string and the FK;
  # a string sets the free-text column; nil leaves both blank.
  # The autocompleter clears the chosen id when the text is edited, so a
  # Participant still chosen is the one the text names.
  def chosen_collector_participant
    id = collector_participant_id.to_i
    return if id <= 0

    Participant.find_by(id:)&.current
  end

  # The collected Participant, when there is exactly one.
  def sole_collector_participant_id
    return unless id

    ids = ObservationParticipant.collected.where(observation_id: id).
          pluck(:participant_id)
    ids.first if ids.one?
  end

  def self.collector_attrs(collector)
    case collector
    when User
      { collector: collector.unique_text_name, collector_user_id: collector.id }
    when Participant
      { collector: collector.collector_text,
        collector_user_id: collector.user_id }
    when String
      collector.blank? ? {} : { collector: collector }
    else
      {}
    end
  end

  # The ID By value in a notes hash; old records hold notes as a String.
  def self.id_by_note(notes)
    notes.to_h[:Field_Slip_ID_By] unless notes.is_a?(String)
  end

  # The "ID By" note for a person: a textile user link for an account,
  # the name of a Participant with none, nil for anything else.
  def self.id_by_text(person)
    case person
    when User then person.textile_name
    when Participant then person.user&.textile_name || person.name
    end
  end

  # "_user <ref>_" textile markup, where <ref> is a login or full name. The
  # closing "_" must be the delimiter (followed by a non-word char or
  # end-of-string) so logins/names with internal underscores survive
  # ("_user tyler_irvin_" -> "tyler_irvin"). Shared by the save-time collector
  # reconcile and the CollectorNotesSeeder backfill.
  COLLECTOR_USER_MARKUP = /_user\s+(.+?)_(?=\W|\z)/

  # rubocop:disable MO/NoLongCommentBlock
  # Resolve a raw collector string to normalized column attributes:
  # { collector: <display string or nil>, collector_user_id: <id or nil> }.
  # Resolution order (first hit wins):
  #   1. blank                                   -> { nil, nil }
  #   2. "_user <ref>_" markup                   -> the referenced MO user
  #   3. the already-linked `existing` user      -> preserved (autocomplete
  #      selection / backfilled-claimed identity, matched by unique_text_name)
  #   4. the `owner` (login / name / unique_text_name)
  #   5. match_inat: a User#inat_username        -> that user
  #   6. an exact, unique login or name          -> that user
  #   7. otherwise                               -> free text, no FK
  # When a user is resolved, the display string is normalized to that
  # user's unique_text_name so the column stays consistent with the FK.
  # This is the EXACT resolver used on every save; the migration layers a
  # fuzzy owner-name match on top of a free-text result.
  # rubocop:enable MO/NoLongCommentBlock
  def self.resolve_collector(raw, owner: nil, existing: nil, match_inat: false)
    string = raw.to_s.strip
    return { collector: nil, collector_user_id: nil } if string.blank?

    user = collector_user_for(string, owner:, existing:, match_inat:)
    return collector_attrs(user) if user

    { collector: string[0, 1024], collector_user_id: nil }
  end

  def self.collector_user_for(string, owner:, existing:, match_inat:)
    if (ref = string[COLLECTOR_USER_MARKUP, 1])
      return user_by_login_or_name(ref.strip)
    end

    preserved_collector_user(string, owner:, existing:) ||
      (match_inat && User.find_by(inat_username: string)) ||
      user_by_login_or_name(string)
  end

  # The already-linked user (autocomplete selection / backfilled-claimed
  # identity) or the owner, when the string still names them.
  def self.preserved_collector_user(string, owner:, existing:)
    return existing if existing && string == existing.unique_text_name
    return owner if owner && owner_strings(owner).include?(string)

    nil
  end

  def self.owner_strings(owner)
    [owner.login, owner.name, owner.unique_text_name].compact_blank
  end

  # A login (exact) or a name that is unique among users.
  def self.user_by_login_or_name(ref)
    ref = ref.to_s.strip
    return if ref.blank?

    User.find_by(login: ref) ||
      unique_name_match(ref) ||
      User.lookup_unique_text_name(ref)
  end

  # A name unique among users (so it identifies one person unambiguously).
  def self.unique_name_match(ref)
    named = User.where(name: ref)
    named.one? ? named.first : nil
  end

  def location?
    false
  end

  def observation?
    true
  end

  def can_edit?(user)
    Project.can_edit?(self, user) || is_collector?(user)
  end

  # A user is the collector when the linked FK is theirs. During the expand
  # window — before the backfill links the column and the contract migration
  # strips notes — fall back to the legacy notes[:Collector] markup so a
  # legacy collector keeps edit permission. Inert once notes are stripped.
  def is_collector?(user)
    return false unless user
    return collector_user_id == user.id if collector_user_id
    return false if collector.present?

    notes[:Collector].to_s.include?("_user #{user.login}_")
  end

  def project_admin?(user)
    Project.admin_power?(self, user)
  end

  # There is no value to keeping a collection number record after all its
  # observations are destroyed or removed from it.
  def destroy_orphaned_collection_numbers
    collection_numbers.each do |col_num|
      # SQL count so we don't lazy-load `col_num.observations`
      # under strict_loading.
      next if col_num.observations.where.not(id: id).exists?

      col_num.destroy_without_callbacks
    end
  end

  # Cache location and name data used by content filters.
  # `classification` cache was dropped in discussion #4163 — clade
  # filtering now reads it from `names.classification` directly.
  #
  # `where` is reconciled when it moves on its own, not only when
  # location_id does: an attached Location's name is what the column
  # holds, and the region scope matches the column rather than joining
  # locations, so a `where` left disagreeing takes the observation out
  # of its own region until the nightly refresh puts it back.
  def cache_content_filter_data
    cache_name_data if name && name_id_changed?
    cache_location_data if location_id_changed? || where_changed?
  end

  def cache_name_data
    self.lifeform = name.lifeform
    self.text_name = name.text_name
  end

  def cache_location_data
    return clear_cached_location_data unless location

    self.where = location.name
    # Only cache coordinates for locations within the box_area threshold
    if location.box_area <= MO.obs_location_max_area
      self.location_lat = location.center_lat
      self.location_lng = location.center_lng
    else
      self.location_lat = nil
      self.location_lng = nil
    end
  end

  def clear_cached_location_data
    # Don't clear where if it was explicitly set by the user
    self.where = nil unless where_changed?
    self.location_lat = nil
    self.location_lng = nil
  end

  # This is meant to be run nightly to ensure that the cached name
  # and location data used by content filters is kept in sync.
  # `classification` is no longer cached on observations (discussion
  # #4163) — content filters read it from `names.classification`.
  def self.refresh_content_filter_caches(dry_run: false)
    refresh_cached_column(type: "name", foreign: "lifeform",
                          dry_run: dry_run) +
      refresh_cached_column(type: "name", foreign: "text_name",
                            dry_run: dry_run) +
      refresh_cached_column(type: "location", foreign: "name", local: "where",
                            dry_run: dry_run)
  end

  # Refresh a column which is a mirror of a foreign column.  Fixes all the
  # errors, and reports which ids were broken.
  def self.refresh_cached_column(type: nil, foreign: nil, local: foreign,
                                 dry_run: false)
    tbl = type.camelize.constantize.arel_table
    query = Observation.joins(type.to_sym).
            where(Observation[local.to_sym].not_eq(tbl[foreign.to_sym]))
    msgs = query.map do |obs|
      "Fixing #{type} #{foreign} for obs ##{obs.id}, " \
        "was #{obs.send(local).inspect}."
    end
    unless dry_run
      query.update_all(
        Observation[local.to_sym].eq(tbl[foreign.to_sym]).to_sql
      )
    end
    msgs
  end

  # Check for any observations whose consensus is a misspelled name.  This can
  # mess up the mirrors because misspelled names are "invisible", so their
  # classification and lifeform and such will not necessarily be kept up to
  # date.  Fixes and returns a messages for each one that was wrong.
  # Used by MiscDataRepairsJob
  def self.make_sure_no_observations_are_misspelled(dry_run: false)
    query = Observation.joins(:name).
            where(Name[:correct_spelling_id].not_eq(nil))
    msgs = query.pluck(Observation[:id], Name[:text_name]).
           map do |id, search_name|
             "Observation ##{id} was misspelled: #{search_name.inspect}"
           end
    unless dry_run
      query.update_all(
        Observation[:name_id].eq(Name[:correct_spelling_id]).to_sql
      )
    end
    msgs
  end

  # Use the original definition of `needs_id` to set the column values.
  # Used by MiscDataRepairsJob
  def self.refresh_needs_naming_column(dry_run: false)
    # Need to repeat `needs_naming:false` even though AR will optimize it out
    # and it'll only appear once in the resulting WHERE condition. Go figure.
    query = Observation.
            where(needs_naming: false).has_no_confident_name.
            or(where(needs_naming: false).with_name_above_genus)
    msgs = query.map do |obs|
      "Observation #{obs.id}, #{obs.text_name}, needs a name."
    end
    query.update_all(needs_naming: true) unless dry_run
    msgs
  end

  def update_view_stats(current_user = nil)
    super
    return if current_user.blank?

    @old_last_viewed_by ||= {}
    @old_last_viewed_by[current_user.id] = last_viewed_by(current_user)
    ObservationView.update_view_stats(id, current_user.id)
  end

  def last_viewed_by(user)
    observation_views.find_by(user: user)&.last_view
  end

  def old_last_viewed_by(user)
    @old_last_viewed_by && @old_last_viewed_by[user&.id]
  end

  # Overrides AR `touch` in this context only, to cache a
  # log_updated_at value. `save` rather than `touch`, since an
  # Observation's save callbacks are wanted here.
  #
  # A save that comes back false used to leave log_updated_at dirty on
  # the object, and the next `with_lock` on it refused to lock a record
  # carrying unsaved changes -- an error three frames from its cause,
  # naming the attribute and nothing about why the save failed. Say
  # what went wrong and drop the one change, so a later lock works.
  def touch_when_logging
    self.log_updated_at = Time.zone.now
    return if save

    Rails.logger.warn(
      "Observation #{id}: log_updated_at save failed, " \
      "#{errors.full_messages.join("; ").presence || "no validation errors"}"
    )
    restore_attributes([:log_updated_at])
  end

  ##############################################################################
  #
  #  :section: Location Stuff
  #
  ##############################################################################

  private

  # Use the eager-loaded `:location` when its id still matches
  # `location_id` (the show/index render path). Fall back to an FK
  # fetch when callers reach `place_name` after a `location_id =`
  # assignment invalidated the cached target, so we don't lazy-load
  # against strict_loading. (Overrides HasPlaceName's default, which
  # just calls the `location` association directly.)
  def location_for_place_name
    cached = association(:location).target if association(:location).loaded?
    return cached if cached && cached.id == location_id

    Location.find_by(id: location_id) if location_id
  end

  public

  # Useful for forms in which date is entered in YYYYMMDD format: When form tag
  # helper creates input field, it reads obs.when_str and gets date in
  # YYYYMMDD.  When form submits, assigning string to obs.when_str saves string
  # verbatim in @when_str, and if it is valid, sets the actual when field.
  # When you go to save the observation, it detects invalid format and prevents
  # save.  When it renders form again, it notes the error, populates the input
  # field with the old invalid string for editing, and colors it red.
  def when_str
    @when_str || self.when.strftime("%Y-%m-%d")
  end

  def when_str=(val)
    @when_str = val
    begin
      self.when = val if Date.parse(val)
    rescue ArgumentError
    end
  end

  def lat=(val)
    lat = Location.parse_latitude(val)
    lat = val if lat.nil? && val.present?
    self[:lat] = lat
  end

  def lng=(val)
    lng = Location.parse_longitude(val)
    lng = val if lng.nil? && val.present?
    self[:lng] = lng
  end

  def alt=(val)
    alt = Location.parse_altitude(val)
    alt = val if alt.nil? && val.present?
    self[:alt] = alt
  end

  # Kilometers of slack between an observation's GPS and its
  # location's bounding box before we consider the GPS "dubious" and
  # stop matching it in GPS-based searches (issue #4159). At 50 km
  # the false-positive rate from narrow location bboxes (tight trail
  # or park polygons with GPS from nearby photos) is low while clear
  # data errors (hemisphere flips, wrong country, lab-photo GPS) are
  # still caught.
  DUBIOUS_GPS_KM = 50

  # Is lat/lng more than DUBIOUS_GPS_KM from the location's bbox?
  # Reads the cached `gps_dubious` column when populated; falls back
  # to recomputing for unsaved/just-built records.
  def lat_lng_dubious?
    return compute_gps_dubious? if new_record? || gps_inputs_changed?

    gps_dubious
  end

  # A reflection's public GPS from iNat as { lat:, lng:, margin_m: }, or nil.
  # iNat blurs the public point of an obscured observation, while `lat` and
  # `lng` may hold the private one.
  def public_gps
    return unless reflection? && inat_public_lat && inat_public_lng

    { lat: inat_public_lat.to_f, lng: inat_public_lng.to_f,
      margin_m: inat_public_accuracy.to_f }
  end

  def compute_gps_dubious?
    return false unless lat && lng && location

    location.km_from_point(lat, lng) > DUBIOUS_GPS_KM
  end

  def gps_inputs_changed?
    will_save_change_to_attribute?(:lat) ||
      will_save_change_to_attribute?(:lng) ||
      will_save_change_to_attribute?(:location_id)
  end

  # Returns latitude if public or if the current user owns the observation.
  # The user should also be able to see hidden latitudes if they are an admin
  # or they are members of a project that the observation belongs to, but
  # those are harder to determine. This catches the majority of cases.
  def public_lat
    gps_hidden && user_id != @current_user&.id ? nil : lat
  end

  def public_lng
    gps_hidden && user_id != @current_user&.id ? nil : lng
  end

  def reveal_location?(user)
    !gps_hidden || can_edit?(user) || project_admin?(user)
  end

  def saved_change_to_place?
    saved_change_to_location_id? || saved_change_to_where?
  end

  ##############################################################################
  #
  #  :section: Notes
  #
  ##############################################################################
  # rubocop:disable MO/NoLongCommentBlock
  #
  # Notes are arbitrary text supplied by the User.
  # They are read and written as a serialized Hash.
  #
  # The Hash keys are:
  #   - key(s) from the User's notes template, and
  #   - a general Other key supplied by the system.
  #
  # Keys with empty values are not saved.
  #
  # The notes template is a comma-separated list of arbitrary keys (except for
  # the following which are reserved for the system: "Other", "other", etc., and
  # translations thereof.
  # Sample observation.notes
  #  { }                                        no notes
  #  { Other: "rare" }                          generalized notes
  #  { Cap: "red", stem: "white" }              With only user-supplied keys
  #  { Cap: "red", stem: "white", Other: rare } both user-supplied and general
  #
  # The create Observation form displays separate fields for the keys in the
  # following order:
  #   - each key in the notes template, in the order listed in the template; and
  #   - Other.
  #
  # The edit Observation form displays separate fields in the following order:
  #   - each key in the notes template, in the order listed in the template;
  #   - each "orphaned" key -- one which is neither in the template nor Other;
  #   - Other.
  #
  # The show Observation view displays notes as follows, with Other underscored:
  #   no notes - nothing shown
  #   only generalized notes:
  #     Notes: value
  #   only user-supplied keys:
  #     Notes:
  #     First user key: value
  #     Second user key: value
  #     ...
  #   both user-supplied and general Other keys:
  #     Notes:
  #     First user key: value
  #     Second user key: value
  #     ...
  #     Other: value
  # Because keys with empty values are not saved in observation.notes, they are
  # not displayed with show Observaation.
  #
  # Notes are exported as shown, except that the intial "Notes:" caption is
  # omitted, and any markup is stripped from the keys.
  # rubocop:enable MO/NoLongCommentBlock

  serialize :notes, coder: YAML
  serialize :skeleton_omissions, coder: JSON

  # value of observation.notes if there are no notes
  def self.no_notes
    {}
  end

  def notes
    value = read_attribute(:notes)
    return Observation.no_notes unless value.is_a?(Hash)

    NotesHash.new(value)
  end

  # Notes to render on this observation's show page. For the primary
  # observation of a multi-member occurrence this is the per-key merge
  # across the occurrence (Occurrence#merged_notes), so the primary
  # surfaces its siblings' notes rather than only its own. Every other
  # case -- a non-primary sibling, or an observation not in an
  # occurrence -- shows its own notes unchanged.
  def display_notes
    return notes unless shows_merged_notes?

    occurrence.merged_notes
  end

  # True only for the primary observation of an occurrence that has more
  # than one member -- the one case where the show page merges notes.
  def shows_merged_notes?
    occurrence_primary? && occurrence.observations.many?
  end

  # True when this observation is the primary of its occurrence.
  def occurrence_primary?
    occ = occurrence
    occ.present? && occ.primary_observation_id == id
  end

  # Key used for general Observation.notes
  # (notes which were not entered in a notes_template field)
  def self.other_notes_key
    :Other
  end

  # convenience wrapper around class method of same name
  delegate :other_notes_key, to: :Observation

  # other_notes_key as a String
  # Makes it easy to combine with notes_template
  def self.other_notes_part
    other_notes_key.to_s
  end

  delegate :other_notes_part, to: :Observation

  def other_notes
    notes ? notes[other_notes_key] : nil
  end

  def other_notes=(val)
    self.notes ||= {}
    notes[other_notes_key] = val
  end

  # id of view textarea for a Notes heading. Used in tests
  def self.notes_part_id(part)
    "#{notes_area_id_prefix}#{part.tr(" ", "_")}"
  end

  delegate :notes_part_id, to: :Observation

  # prefix for id of textarea
  def self.notes_area_id_prefix
    "observation_notes_"
  end

  # Value of notes part. Falls back to a case-insensitive match on
  # the stored key, since `notes_orphaned_parts` dedups
  # case-insensitively -- a template heading can legitimately own a
  # stored key differing only in case (e.g. "odor/taste" in a
  # template vs. a field slip's stored :"Odor/Taste"). Without the
  # fallback that part renders blank and the value is dropped.
  def notes_part_value(part)
    return "" if notes.blank?

    key = notes_normalized_key(part)
    return notes[key] if notes.key?(key)

    other = notes_key_matching(key)
    other ? notes[other] : nil
  end

  # The stored notes key equal to `key` ignoring case, if any.
  def notes_key_matching(key)
    target = key.to_s.downcase
    notes.keys.find { |stored| stored.to_s.downcase == target }
  end

  # Change spaces to underscores in keys
  #   notes_normalized_key("Nearby trees") #=> :Nearby_trees
  #   notes_normalized_key(:Other)         #=> :Other
  def self.notes_normalized_key(part)
    part.to_s.tr(" ", "_").to_sym
  end

  delegate :notes_normalized_key, to: :Observation

  # The key the iNat import snapshot part is stored under (Inat::Obs#
  # notes) and looked up by (Views::Controllers::Observations::Show::
  # NotesPanel). Pinned to MO.default_locale rather than the ambient
  # I18n.locale -- an import job has no per-request locale, and a
  # later viewer's locale is independent of whatever locale was
  # active at import, so both ends need this to resolve the same way
  # regardless of which locale happens to be active when each runs.
  def self.inat_snapshot_key
    I18n.with_locale(MO.default_locale) do
      notes_normalized_key(:inat_snapshot_caption.l)
    end
  end

  # rubocop:disable MO/NoLongCommentBlock
  # Array of note parts (Strings) to display in create & edit form,
  # in following (display) order. Used by views.
  #   notes_template fields
  #   orphaned fields (field in obs, but not in notes_template, not "Other")
  #   "Other"
  # Example outputs:
  #   ["Other"]
  #   ["orphaned_part", "Other"]
  #   ["template_1st_part", "template_2nd_part", "Other"]
  #   ["template_1st_part", "template_2nd_part", "orphaned_part", "Other"]
  #
  # `extra` holds headings a caller wants shown whether or not this
  # observation has values for them yet -- the field-slip headings on
  # the observation form. They sit after the template and orphaned
  # parts, and drop out when an earlier part already claims the same
  # heading, so one the user configured keeps its position.
  # rubocop:enable MO/NoLongCommentBlock
  def form_notes_parts(user, extra: [])
    parts = user.notes_template_parts
    parts += notes_orphaned_parts(user) if notes.present?
    parts + unclaimed_notes_parts(extra, parts) + [other_notes_part]
  end

  # Those of `extra` no earlier part (or "Other") already claims.
  def unclaimed_notes_parts(extra, existing)
    return [] if extra.blank?

    seen = (existing + [other_notes_part]).
           to_set { |part| notes_comparison_key(part) }
    extra.each_with_object([]) do |part, result|
      key = notes_comparison_key(part)
      next if seen.include?(key)

      result << part
      seen << key
    end
  end

  # How two note headings are told apart: underscores and spaces are
  # interchangeable, case is not significant. Shared by every dedup below
  # so they can't drift out of agreement.
  def notes_comparison_key(part)
    normalize_for_display(part).downcase
  end

  # Array of notes parts (Strings) which are
  # neither in the notes_template nor the caption for other notes
  # Note that underscores (_) get translated to spaces ( ) here.
  def notes_orphaned_parts(user)
    return [] if notes.blank?

    known_keys = (user.notes_template_parts + [other_notes_part]).
                 to_set { |part| notes_comparison_key(part) }
    notes.keys.each_with_object([]) do |key, result|
      normalized_key = notes_comparison_key(key)
      next if known_keys.include?(normalized_key)

      result << normalize_for_display(key)
      known_keys << normalized_key
    end
  end

  # notes as a String, captions (keys) without added formstting,
  # omitting "Other" if it's the only caption.
  #  notes: {}                                 ::=> ""
  #  notes: { Other: "abc" }                   ::=> "abc"
  #  notes: { cap: "red" }                     ::=> "cap: red"
  #  notes: { cap: "red", stem: , Other: "x" } ::=> "cap: red
  #                                                  stem:
  #                                                  Other: x"
  def self.export_formatted(notes, markup = nil)
    return "" if notes.blank?

    return notes[other_notes_key] if notes.keys == [other_notes_key]

    result = notes.each_with_object(+"") do |(key, value), str|
      str << "#{markup}#{key.to_s.tr("_", " ")}#{markup}: #{value}\n"
    end
    result.chomp
  end

  # wraps Class method with slightly different name
  def notes_export_formatted
    Observation.export_formatted(notes)
  end

  # Notes (or other hash) as a String, captions (keys) with added formstting,
  # omitting "Other" if it's the only caption.
  #
  # Used in views which display notes
  #  notes: {}                                 => ""
  #  notes: { Other: "abc" }                   => "abc"
  #  notes: { cap: "red" }                     => "+cap+: red"
  #  notes: { cap: "red", stem: , other: "x" } => "+cap+: red
  #                                                +stem+:
  #                                                +Other+: x"
  def self.show_formatted(notes)
    export_formatted(notes, "+")
  end

  # wraps Class method with slightly different name
  def notes_show_formatted
    Observation.show_formatted(notes)
  end

  ##############################################################################
  #
  #  :section: Name Formats
  #
  ##############################################################################

  # Name in plain text with id to make it unique, never nil.
  def unique_text_name(user = nil)
    string_with_id(name.real_search_name(user))
  end

  # Textile-marked-up name, never nil. `user` is who's *looking* (nil
  # => no viewer-specific formatting).
  def format_name(user = nil)
    name.observation_name(user)
  end

  # Textile-marked-up name with id to make it unique, never nil.
  def unique_format_name(user = nil)
    string_with_id(name.observation_name(user))
  rescue StandardError
    ""
  end

  ##############################################################################
  #
  #  :section: Namings and Votes
  #
  ##############################################################################

  # Dump out the situation as the observation sees it.  Useful for debugging
  # problems with reloading requirements.
  def dump_votes
    namings.map do |n|
      str = "#{n.id} #{n.name.real_search_name}: "
      if n.votes.empty?
        str += "no votes"
      else
        votes = n.votes.map do |v|
          "#{v.user.login}=#{v.value}" + (v.favorite ? "(*)" : "")
        end
        str += votes.join(", ")
      end
      str
    end.join("\n")
  end

  ##############################################################################
  #
  #  :section: Images
  #
  ##############################################################################

  # Add Image to this Observation, making it the thumbnail if none set already.
  # Saves changes.  Returns Image.
  def add_image(img)
    unless images.include?(img)
      images << img
      # Check the FK, not the association: reading `thumb_image` after
      # the form assigned a new thumb_image_id would lazy-load, which
      # strict_loading (edit_includes) forbids.
      self.thumb_image = img unless thumb_image_id
      self.updated_at = Time.zone.now
      track_change(:added_image)
      save
      reload
    end
    img
  end

  # An observation with images should always have a thumbnail. Before
  # 2026-07-25 a newly attached image did not become the default
  # thumbnail, so observations could be saved with images and a null
  # `thumb_image_id`, which renders as a blank box in the indexes
  # (#5314 follow-up). Self-heal here so no save can persist that
  # state again. Only when the images are already loaded -- this must
  # not add a query to the hot create path (where the first save
  # happens before any image is attached), and must not lazy-load
  # under the edit form's strict_loading.
  def ensure_thumb_image_present
    return if thumb_image_id.present?

    self.thumb_image_id = replacement_thumb_image_id
  end

  # The image to adopt as thumbnail for an observation saved without
  # one. An observation's images are preferred; a member holding no
  # image takes a sibling's image (the cross-observation thumbnail the
  # show page already pools -- #5317). Kept query-free on the hot
  # paths: a loaded image set is read in memory, and an observation
  # with no occurrence (a plain create or edit) issues no query. The
  # occurrence branch uses ObservationImage directly rather than the
  # `images` association, so it is safe under the edit form's
  # strict_loading.
  def replacement_thumb_image_id
    if images.loaded?
      # In memory: an attached image if present (a loaded-empty set
      # proves there are none, so no query), else a sibling's.
      images.min_by(&:id)&.id || sibling_thumb_image_id
    elsif occurrence_id
      # Not loaded, but in an occurrence: attached image, then sibling.
      ObservationImage.where(observation_id: id).minimum(:image_id) ||
        sibling_thumb_image_id
    end
    # Not loaded and no occurrence (a plain create or edit): no query.
  end

  # The oldest image among this observation's occurrence siblings, by a
  # direct ObservationImage query (strict_loading-safe), or nil when it
  # has no occurrence.
  def sibling_thumb_image_id
    return nil unless occurrence_id

    ObservationImage.where(
      observation_id: Observation.where(occurrence_id: occurrence_id).
                      where.not(id: id).select(:id)
    ).minimum(:image_id)
  end

  # List of images attached to this Observation, sorted
  # for the show/edit pages with the thumb_image first
  def images_sorted
    images.sort_by do |img|
      img.id == thumb_image_id ? -1 : img.id
    end
  end

  # Removes an Image from this Observation.  If it's the thumbnail, changes
  # thumbnail to next available Image.  Saves change to thumbnail, might save
  # change to Image.  Returns Image.
  def remove_image(img)
    if images.include?(img) || thumb_image_id == img.id
      images.delete(img)
      track_change(:removed_image)
      if thumb_image_id == img.id
        update(thumb_image: next_thumb_image)
      else
        # Touch to trigger after_commit within proper transaction flow
        touch
      end
    end
    img
  end

  # Next thumbnail candidate: oldest own image first, then occurrence
  def next_thumb_image
    own = images.loaded? ? images.min_by(&:id) : images.order(:id).first
    return own if own
    return nil unless occurrence

    Image.joins(:observation_images).
      where(observation_images: {
              observation_id: Observation.where(occurrence_id: occurrence_id).
                              where.not(id: id).select(:id)
            }).
      order(:id).first
  end

  # Determines if an obs can have the Naming "_Imageless_"
  # N+1: maybe move method to NamingConsensus and
  # Add species_lists and herbarium_records to naming_includes
  def has_backup_data?
    !thumb_image_id.nil? ||
      species_lists.any? ||
      herbarium_records.any? ||
      specimen ||
      notes.length >= 100
  end

  ##############################################################################
  #
  #  :section: Specimens
  #
  ##############################################################################

  def turn_off_specimen_if_no_more_records
    return unless specimen
    # SQL `exists?` instead of loading the associations — keeps
    # the caller from needing to `.reload` (which would drop the
    # `show_includes` eager-loads from the strict-loading scope).
    return if observation_collection_numbers.exists?
    return if observation_herbarium_records.exists?
    return if sequences.exists?
    return if field_slip_id

    update(specimen: false)
  end

  ##############################################################################
  #
  #  :section: Sources
  #
  ##############################################################################

  # Which agent created this observation?
  # The `mo_inat_import` value (5) was retired in #4209; imported
  # observations are now identified by `import_link.present?` (#4299),
  # not by an entry-agent enum value.
  enum :source, {
    mo_website: 1,
    mo_android_app: 2,
    mo_iphone_app: 3,
    mo_api: 4
  }

  # The ExternalLink (if any) recording where this observation was imported
  # from — the external-source axis of #4208 (#4299). At most one per obs.
  # Uses the loaded `external_links` association when present (grid box,
  # show page) to avoid a query; otherwise queries only the import row.
  def import_link
    if external_links.loaded?
      external_links.detect(&:import?)
    else
      external_links.import.first
    end
  end

  # True when this observation is a read-only reflection of an imported
  # source (#4214): its scalar core (date/location/GPS/notes) mirrors the
  # source and is refreshed from it by resync (#4215), so MO-side edits to
  # those fields are blocked. The name is deliberately not in that list --
  # iNat's identifications are mirrored at import time only, and tracking
  # them afterwards waits on the identification-sync slice of #4215.
  # `reflected_at` is stamped at import time for new imports (clean by
  # construction) and by the #4585 resolution engine for the verified
  # backlog; NULL means editable (not a reflection).
  def reflection?
    reflected_at.present?
  end

  # All read-only reflections in this observation's occurrence -- the
  # set an occurrence-wide resync (#4215) refreshes. Sync is an
  # occurrence-level event: users want every mirrored record current at
  # once, not per-record control. An observation with no occurrence is
  # treated as an occurrence of one.
  def sync_reflections
    members = occurrence ? occurrence.observations : [self]
    members.select(&:reflection?)
  end

  # Whether this observation's page offers a Sync button. Any logged-in
  # user may trigger a sync -- it applies no user input, converging on
  # source-canonical data, the same refresh the scheduled batch performs
  # with no user at all (#4215).
  def syncable?
    sync_reflections.any?
  end

  # Most recent resync of any reflection in the occurrence, or nil when
  # none has synced yet. The max, not the min: the scheduled batch only
  # stamps reflections that changed at the source.
  def last_synced_at
    sync_reflections.filter_map { |obs| obs.import_link&.last_synced_at }.max
  end

  # Do we want to prominently advertise the source of this observation?
  # An import link makes it noteworthy; otherwise a non-website entry agent.
  def source_noteworthy?
    return true if import_link.present?

    source.present? && source != "mo_website"
  end

  ##############################################################################
  #
  #  :section: Callbacks
  #
  ##############################################################################

  # Callback that updates a User's contribution after adding an Observation to
  # a SpeciesList.
  def add_spl_callback(spl)
    tmp_id = user_id
    tmp_id ||= spl.user_id if spl.respond_to?(:user_id)
    UserStats.update_contribution(:add, :species_list_entries, tmp_id)
  end

  # Callback that updates a User's contribution after removing an Observation
  # from a SpeciesList.
  def remove_spl_callback(spl)
    tmp_id = user_id
    tmp_id ||= spl.user_id if spl.respond_to?(:user_id)
    UserStats.update_contribution(:del, :species_list_entries, tmp_id)
  end

  # Callback that logs an Observation's destruction on all of its
  # SpeciesList's.  (Also saves list of Namings so they can be destroyed
  # by hand afterword without causing superfluous calc_consensuses.)
  def notify_species_lists
    # Tell all the species_lists it belonged to.
    species_lists.each do |spl|
      spl.log(:log_observation_destroyed2, user: current_user,
                                           name: unique_format_name,
                                           touch: false)
    end

    # Save namings so we can delete them after it's dead.
    @old_namings = namings
  end

  # Callback that destroys an Observation's Naming's (carefully) after the
  # Observation is destroyed.
  def destroy_dependents
    @old_namings.each do |naming|
      naming.current_user = naming.observation.current_user
      naming.observation = nil # (tells it not to recalc consensus)
      naming.destroy
    end
  end

  # Callback that tracks which fields changed for email notifications.
  def notify_users_after_change
    track_change(:date) if saved_change_to_when?
    track_change(:location) if saved_change_to_place?
    track_change(:notes) if saved_change_to_notes?
    track_change(:specimen) if saved_change_to_specimen?
    track_change(:thumb_image_id) if saved_change_to_thumb_image_id?
    return unless saved_change_to_is_collection_location?

    track_change(:is_collection_location)
  end

  # Callback that sends destroy notification before observation is destroyed.
  # This must be sent immediately since the observation won't exist after.
  def notify_users_before_destroy
    send_observation_destroyed_emails
  end

  # Update occurrence's cached has_specimen when specimen changes.
  def update_occurrence_specimen_cache
    return unless saved_change_to_specimen? && occurrence

    occurrence.recompute_has_specimen!
  end

  # Clean up occurrence after an observation is destroyed.
  # Reassigns default if needed, then destroys if < 2 obs remain.
  def cleanup_occurrence
    return unless occurrence_id

    occ = Occurrence.find_by(id: occurrence_id)
    return unless occ

    reassign_occurrence_primary(occ) if occ.primary_observation_id == id
    return unless Occurrence.exists?(occ.id)

    occ.reload
    occ.destroy_if_incomplete!
  end

  # When an observation moves to a different occurrence, fix up both
  # sides: the old occurrence's primary/has_specimen (after save, so
  # this observation no longer counts as a member when repointing
  # the primary), and the new occurrence's has_specimen (which
  # update_occurrence_specimen_cache doesn't refresh on a membership
  # change alone). Detaching (occurrence -> nil) is excluded; those
  # flows handle cleanup separately.
  def cleanup_abandoned_occurrence
    old_id, new_id = saved_change_to_occurrence_id
    return unless old_id && new_id

    cleanup_old_occurrence_after_move(old_id)
    reset_thumbnail_left_behind
    occurrence&.recompute_has_specimen!
  end

  def cleanup_old_occurrence_after_move(old_id)
    old_occ = Occurrence.find_by(id: old_id)
    return unless old_occ

    reassign_occurrence_primary(old_occ) if old_occ.primary_observation_id == id
    return if old_occ.destroyed?

    old_occ.reassign_thumbnails_from(self)
    old_occ.reload
    old_occ.destroy_if_incomplete!
    old_occ.recompute_has_specimen! unless old_occ.destroyed?
  end

  # A thumbnail borrowed from a sibling in the old occurrence is not
  # reachable from the new one. update_columns: an after_update
  # callback must not re-enter the save callbacks.
  def reset_thumbnail_left_behind
    return if thumb_image_id.nil? || thumb_image_reachable?

    update_columns(thumb_image_id: next_thumb_image&.id,
                   updated_at: Time.zone.now)
  end

  def thumb_image_reachable?
    return true if image_ids.include?(thumb_image_id)
    return false unless occurrence

    ObservationImage.exists?(image_id: thumb_image_id,
                             observation_id: occurrence.observation_ids)
  end

  # An occurrence this observation already sits in that carries no
  # slip -- a reflection's Edit-companion occurrence -- takes the slip,
  # so its other members stay under it instead of being stranded when
  # a fresh occurrence is built around this observation alone.
  def adopt_slip_onto_occurrence(slip)
    return nil unless occurrence && occurrence.field_slip_id.nil?

    # update! on purpose: the validations that can fail here (slip on
    # another occurrence, primary not a member, over the member cap)
    # mean the occurrence is already inconsistent, and a slip must not
    # be written onto it silently.
    occurrence.update!(field_slip: slip)
    occurrence
  end

  def reassign_occurrence_primary(occ)
    next_obs = occ.observations.order(:created_at).first
    if next_obs
      occ.update!(primary_observation: next_obs)
    else
      occ.destroy!
    end
  end

  # Track a pending change for email notification batching.
  # Uses Thread.current for thread safety across concurrent requests.
  def track_change(change_type)
    key = pending_changes_key
    Thread.current[key] ||= []
    return if Thread.current[key].include?(change_type)

    Thread.current[key] << change_type
  end

  # Returns and clears the list of pending changes.
  def pending_changes
    key = pending_changes_key
    changes = Thread.current[key] || []
    Thread.current[key] = nil
    changes
  end

  # Unique key per observation instance for thread-local storage.
  def pending_changes_key
    :"observation_#{id}_pending_changes"
  end

  # Send batched observation change emails. Called after all changes are made.
  # Migrated from QueuedEmail::ObservationChange to deliver_later.
  def flush_observation_change_emails
    changes = pending_changes
    return if changes.empty?

    sender = user
    recipients = finalize_recipients!(interested_users, sender)
    note = changes.join(",")

    recipients.each do |receiver|
      ObservationChangeMailer.build(
        sender:, receiver:, observation: self, note:, time: updated_at
      ).deliver_later
    end
  end

  # Send immediate destroy notification (can't batch - obs is being deleted).
  def send_observation_destroyed_emails
    sender = user
    recipients = finalize_recipients!(interested_users, sender)
    note = unique_format_name(current_user)

    recipients.each do |receiver|
      ObservationChangeMailer.build(
        sender:, receiver:, observation: nil, note:, time: Time.zone.now
      ).deliver_later
    end
  end

  # Get list of users interested in this observation (for email notifications).
  def interested_users
    interests.select(&:watching?).filter_map(&:user).uniq
  end

  # Send email notifications upon change to consensus.
  #
  #   old_name = obs.name
  #   obs.name = new_name
  #   obs.announce_consensus_change(old_name, new_name, current_user)
  #
  # `current_user` may be nil (e.g. an automated consensus recalculation
  # with no attributable acting user) - `user_log_consensus_change` and
  # `ConsensusChangeMailer`'s sender both handle that.
  def announce_consensus_change(old_name, new_name, current_user,
                                email: true)
    user_log_consensus_change(old_name, new_name, current_user)
    return unless email

    # Change can trigger emails.
    owner  = user
    sender = current_user
    recipients = []

    # Tell owner of observation if they want.
    recipients.push(owner) if owner&.email_observations_consensus

    # Send to people who have registered interest.
    # Also remove everyone who has explicitly said they are NOT interested.
    Interest.update_recipients!(interests, recipients)

    finalize_recipients!(recipients, sender).each do |receiver|
      ConsensusChangeMailer.build(
        sender:, receiver:, observation: self, old_name:, new_name:
      ).deliver_later
    end
  end

  def user_log_consensus_change(old_name, new_name, current_user)
    if old_name
      log(:log_consensus_changed, user: current_user,
                                  old: old_name.display_name(current_user),
                                  new: new_name.display_name(current_user))
    else
      log(:log_consensus_created, user: current_user,
                                  name: new_name.display_name(current_user))
    end
  end

  # After defining a location, update any observations using old "where"
  # name. The bulk update can deadlock against concurrent observation
  # saves; one retry after MySQL rolls the victim back is enough.
  def self.define_a_location(location, old_name)
    retried = false
    begin
      Observation.where(where: old_name).
        update_all(where: location.name, location_id: location.id)
    rescue ActiveRecord::Deadlocked
      raise if retried

      retried = true
      retry
    end
  end

  ##############################################################################
  #
  #  :section: Field Slips
  #
  ##############################################################################

  # Textile-marked-up collector for field-slip rendering: a `_user_`
  # link when an MO user is known, else the plain `collector` string, else
  # the legacy notes[:Collector] during the expand window (so an un-backfilled
  # obs still renders its collector — inert once notes are stripped), else
  # nil (a field slip with no recorded collector renders blank). See #4211.
  def collector_textile
    return collector_user.textile_name if collector_user
    return collector if collector.present?

    notes[:Collector].presence
  end

  # True when the collector identity differs from the user who entered
  # the record (foray recorder enters on a collector's behalf, or an
  # import where the importer differs from the iNat collector). Drives
  # the "Entered by:" secondary label on the show page.
  def collector_differs_from_creator?
    if collector_user_id
      collector_user_id != user_id
    elsif collector.present?
      collector != user&.unique_text_name
    else
      false
    end
  end

  # The iNat login an imported collector string names, else nil. An
  # import's free-text collector comes from an iNat collector field or,
  # failing that, the iNat login (`Inat::Obs#collector`); MO does not
  # record which, so a login-shaped string is taken as a login.
  def inat_collector_login
    return unless reflection? && collector_user_id.nil?

    collector if collector.to_s.match?(Inat::Constants::LOGIN_PATTERN)
  end

  # True when no collector identity is recorded and the observation came
  # from a field slip — a foray recorder entered it but the collector was
  # not captured here (it is written on the physical slip). The show page
  # suppresses the "Collector:" line in this case rather than falsely
  # claiming the entering user, leaving only "Entered by:". See #4211.
  def collector_unrecorded?
    collector.blank? && collector_user_id.nil? && field_slip_id.present?
  end

  def field_slip_name
    return notes[:Field_Slip_ID] if notes.include?(:Field_Slip_ID)

    "_name #{name.text_name}_"
  end

  def field_slip_id_by
    return notes[:Field_Slip_ID_By] if notes.include?(:Field_Slip_ID_By)

    # `pick(:user_id)` reads the column directly, avoiding the
    # `namings.find_by(...).user` chain that would trip strict
    # loading on the form autocompleter render path. Filter by
    # `name_id` so we don't touch the `:name` association either.
    user_id = namings.where(name_id:).pick(:user_id)
    return "" unless user_id

    User.find_by(id: user_id)&.textile_name || ""
  end

  def other_codes
    return notes[:Other_Codes] if notes.include?(:Other_Codes)

    ""
  end

  ##############################################################################

  protected

  include Validations # currently only `validate_when`

  validate :check_requirements, :check_when

  def check_requirements
    check_where
    check_user
    check_coordinates
    check_hidden

    return unless @when_str

    begin
      Date.parse(@when_str)
    rescue ArgumentError
      if /^\d{4}-\d{1,2}-\d{1,2}$/.match?(@when_str)
        errors.add(:when_str, :runtime_date_invalid)
      else
        errors.add(:when_str, :runtime_date_should_be_yyyymmdd)
      end
    end
  end

  def check_where
    # Clean off leading/trailing whitespace from +where+.
    self.where = where.strip_squeeze if where
    self.where = nil if where == ""

    if where.to_s.blank? && !location_id
      self.location = Location.unknown
      # errors.add(:where, :validate_observation_where_missing)
    elsif where.to_s.size > 1024
      errors.add(:where, :validate_observation_where_too_long)
    end
  end

  def check_user
    return if user || @current_user

    errors.add(:user, :validate_observation_user_missing)
  end

  def check_coordinates
    check_latitude
    check_longitude
    check_altitude
  end

  def check_latitude
    if lat.blank? && lng.present? ||
       lat.present? && !Location.parse_latitude(lat)
      errors.add(:lat, :runtime_lat_long_error)
    end
  end

  def check_longitude
    if lat.present? && lng.blank? ||
       lng.present? && !Location.parse_longitude(lng)
      errors.add(:lng, :runtime_lat_long_error)
    end
  end

  def check_altitude
    return unless alt.present? && !Location.parse_altitude(alt)

    # As of July 5, 2020 this statement appears to be unreachable
    # because .to_i returns 0 for unparsable strings.
    errors.add(:alt, :runtime_altitude_error)
  end

  def check_hidden
    return unless location&.hidden

    self.gps_hidden = true
  end

  def check_when
    self.when ||= Time.zone.now
    validate_when(self.when, errors)
  end

  private

  def link_inat_citations
    return if reflection? || destroyed?
    return unless saved_change_to_notes? || saved_change_to_occurrence_id?
    return unless Inat::CitationLinker.cites?(notes)

    LinkInatCitationsJob.perform_later(id)
  end

  def normalize_for_display(key)
    key.to_s.tr("_", " ")
  end

  def prefer_minimum_bounding_box_to_earth
    return unless location && Location.is_unknown?(location.name) &&
                  lat.present? && lng.present?

    self.location =
      Location.
      with_minimum_bounding_box_containing_point(lat: lat, lng: lng).
      # Use the unknown location if there's no minimum bounding box.
      # NOTE: jdc As of 20241105, that's possible because the live db unknown
      # location does not contain the entire globe. Its boundaries:
      #             north: 89,
      #  west: -179,          east: 179,
      #            south: -89,
      # Also see ObservationAPI#prefer_minimum_bounding_box_to_earth!
      presence || Location.unknown
  end

  # Keeps the cached `gps_dubious` column in sync on save. Gates the
  # re-computation on attribute changes so untouched obs don't pay the
  # recompute cost on every save.
  def set_gps_dubious
    return unless new_record? || gps_inputs_changed?

    self.gps_dubious = compute_gps_dubious?
  end

  # Native observations default the collector to the entering user, at
  # creation only — so merely viewing/editing a legacy row (collector
  # still null) never silently rewrites it. Imports and explicit form
  # values arrive non-blank and skip this. See #4211.
  def default_collector_to_creator
    return if collector.present? || skip_collector_default

    self.collector = user&.unique_text_name
    self.collector_user_id = user_id
    self.collector_source ||= :owner_default
  end

  # When the collector string changes, re-resolve it through the shared
  # resolver: "_user <ref>_" markup, a bare login/name, the existing linked
  # user (preserving an autocomplete selection or backfilled/claimed
  # identity), or the creator all link the FK; anything else is kept as
  # free text with the FK cleared. The resolver also normalizes the display
  # string to the linked user's unique_text_name. An unchanged collector
  # (e.g. a view-stats save) is left untouched.
  def reconcile_collector_user
    return if syncing_participants
    return unless will_save_change_to_attribute?(:collector) ||
                  will_save_change_to_attribute?(:collector_user_id)

    resolved = chosen_collector_attrs ||
               self.class.resolve_collector(collector, owner: user,
                                                       existing: collector_user)
    self.collector = resolved[:collector]
    self.collector_user_id = resolved[:collector_user_id]
  end

  def chosen_collector_attrs
    participant = chosen_collector_participant
    self.class.collector_attrs(participant) if participant
  end

  def sync_collected_participants
    return if syncing_participants
    return unless saved_change_to_collector? ||
                  saved_change_to_collector_user_id?

    Observation::ParticipantSync.new(self).
      from_collector(collector_source || :entered)
  end

  def sync_identified_participants
    return unless saved_change_to_notes?

    before, after = saved_change_to_notes.map { |n| self.class.id_by_note(n) }
    return if before == after

    Observation::IdentifierSync.new(self).sync!
  end

  def apply_occurrence_collector_rules
    return if syncing_participants || occurrence_id.nil?
    return unless saved_change_to_occurrence_id? ||
                  saved_change_to_collector? ||
                  saved_change_to_collector_user_id?

    Occurrence::CollectorRules.new(occurrence).apply!
  end
end
