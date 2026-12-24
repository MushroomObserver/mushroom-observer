# frozen_string_literal: true

#
#  = Project Model
#
#  A Project is used to encapsulate a collaboration effort to write species
#  descriptions.  Technically, a Project is just defined as a UserGroup of
#  members and a UserGroup of admins, which together own a collection of draft
#  Name Descriptions.
#
#  == Attributes
#
#  id::                Locally unique numerical id, starting at 1.
#  created_at::        Date/time it was first created.
#  updated_at::        Date/time it was last updated.
#  user::              User that created it.
#  admin_group::       UserGroup of admins.
#  user_group::        UserGroup of members.
#  title::             Title string.
#  summary::           Summary of purpose.
#  field_slip_prefix:: Prefix for associated field slip codes
#  open_membership  Enable users to add themselves, disable shared editing
#  location::
#  image::
#  start_date::     start date or nil
#  end_date::       end date or nil
#
#  == Methods
#
#  member?::     Is a given User a member of this Project?
#  is_admin?::      Is a given User an admin for this Project?
#  can_join?::      Can the current user join this Project?
#  can_leave?::     Can the current user leave this Project?
#  current?::       Project (based on dates) has started and hasn't ended
#  user_can_change_membership?:: Can user add/remove obs to/from Project
#  violates_constraints?:: Does a given obs violate the Project constraints
#  count_violations    # of project Observations which violate constraints
#  text_name::         Alias for +title+ for debugging.
#  Proj.can_edit?::    Check if User has permission to edit an Obs/Image/etc.
#  Proj.admin_power?:: Check for admin for a project of this Obs
#
#  ==== Logging
#  log_create::        Log creation.
#  log_update::        Log update.
#  log_destroy::       Log destruction.
#  log_add_member::    Log addition of new member.
#  log_remove_member:: Log removal of member.
#  log_add_admin::     Log addition of new admin.
#  log_remove_admin::  Log removal of admin.
#
#  ==== Callbacks
#  orphan_drafts::     Orphan draft descriptions whe destroyed.
#
###############################################################################
class Project < AbstractModel # rubocop:disable Metrics/ClassLength
  include Date

  belongs_to :admin_group, class_name: "UserGroup"
  belongs_to :location
  belongs_to :image
  belongs_to :rss_log
  belongs_to :user
  belongs_to :user_group

  has_many :admin_group_users, through: :admin_group, source: :users
  has_many :member_group_users, through: :user_group, source: :users
  has_many :project_members, dependent: :destroy
  has_many :members, through: :project_members, source: :users

  has_many :comments, as: :target, dependent: :destroy, inverse_of: :target
  has_many :field_slips, dependent: :nullify
  has_many :field_slip_review_items, dependent: :delete_all
  has_many :interests, as: :target, dependent: :destroy, inverse_of: :target

  # Pure join tables — no destroy callbacks, no further cascades. Use
  # delete_all so destroying a project with thousands of obs doesn't
  # load and per-row-DELETE every join row.
  has_many :project_images, dependent: :delete_all
  has_many :images, through: :project_images

  has_many :project_observations, dependent: :delete_all
  has_many :observations, through: :project_observations,
                          after_add: :invalidate_visible_observations_cache!,
                          after_remove: :invalidate_visible_observations_cache!
  has_many :locations, through: :observations

  has_many :project_excluded_observations, dependent: :delete_all
  has_many :excluded_observations, through: :project_excluded_observations,
                                   source: :observation

  has_many :project_species_lists, dependent: :delete_all
  has_many :species_lists, through: :project_species_lists

  has_many :project_target_names, dependent: :delete_all
  has_many :target_names, through: :project_target_names, source: :name

  has_many :project_target_locations, dependent: :delete_all
  has_many :target_locations, through: :project_target_locations,
                              source: :location

  has_many :aliases, class_name: "ProjectAlias", dependent: :destroy

  has_many :project_external_sites, dependent: :destroy
  has_many :project_alerts, dependent: :destroy

  serialize :alert_recipient_ids, coder: JSON
  after_initialize :ensure_alert_recipient_ids_initialized

  # Projects whose alerts go to somebody. Both kinds of target are
  # required, since the taxa are what an alert is about and the
  # locations are what keep the net from covering the world (#5721).
  # The empty list is written three ways, and each is compared as the
  # serialized attribute rather than as a string.
  scope :alerting, lambda {
    joins(:project_target_names).joins(:project_target_locations).distinct.
      where.not(alert_recipient_ids: [nil, [], ""])
  }

  # Projects that take in matching observations without being asked,
  # which project admins set on the Review tab (#5853).
  scope :adding_automatically, -> { where(add_automatically: true) }

  # What the project already holds from an external site (#5416): how
  # many of its observations carry a link to that site, and how many
  # of those MO imported from there rather than someone linking by
  # hand.
  ExternalSiteHoldings = Data.define(:observations, :linked, :imported)

  def external_site_holdings(site)
    links = ExternalLink.where(external_site: site,
                               target_type: "Observation").
            where(target_id: observations.select(:id))
    ExternalSiteHoldings.new(observations: observations.count,
                             linked: links.distinct.count(:target_id),
                             imported: links.import.distinct.
                                       count(:target_id))
  end

  include HasPlaceName

  before_destroy :orphan_drafts
  # Adding/changing a prefix retroactively claims previously-orphaned
  # field slips whose code matches — but only member-owned ones. See
  # #adopt_matching_field_slips and #4436.
  after_save :adopt_matching_field_slips,
             if: :saved_change_to_field_slip_prefix?
  validates :field_slip_prefix, uniqueness: true, allow_blank: true
  validates :field_slip_prefix,
            allow_blank: true,
            format: { with: /\A[A-Z0-9][A-Z0-9-]*\z/,
                      message: proc { :alphanumerics_only.t } }

  scope :order_by_default,
        -> { order_by(::Query::Projects.default_order) }

  scope :members, lambda { |members|
    ids = Lookup::Users.new(members).ids # User lookup only takes logins or ids
    joins(user_group: :user_group_users).
      merge(UserGroupUser.where(user: ids))
  }
  # Takes multiple name strings or ids, passes include_synonyms
  scope :names, lambda { |lookup:, **args|
    joins(:observations).merge(Observation.names(lookup:, **args))
  }
  scope :title_has,
        ->(phrase) { search_columns(Project[:title], phrase) }
  scope :has_summary,
        ->(bool = true) { not_blank_condition(Project[:summary], bool:) }
  scope :summary_has,
        ->(phrase) { search_columns(Project[:summary], phrase) }
  scope :field_slip_prefix_has,
        ->(phrase) { search_columns(Project[:field_slip_prefix], phrase) }

  scope :has_images,
        ->(bool = true) { joined_relation_condition(:project_images, bool:) }
  scope :has_observations, lambda { |bool = true|
    joined_relation_condition(:project_observations, bool:)
  }
  scope :has_species_lists, lambda { |bool = true|
    joined_relation_condition(:project_species_lists, bool:)
  }

  scope :pattern, lambda { |phrase|
    exact_match_or(phrase) do
      cols = (Project[:title] + Project[:summary].coalesce("") +
              Project[:field_slip_prefix].coalesce(""))
      search_columns(cols, phrase).distinct
    end
  }
  # Accepts multiple regions, see Observation.region for why this is singular
  scope :region, lambda { |place_names|
    where(location: Location.region(place_names))
  }

  scope :user_is_member, lambda { |user|
    user = User.safe_find(user)
    return all unless user

    where(user_group: user.user_groups)
  }

  scope :user_is_admin, lambda { |user|
    user_id = user.is_a?(Integer) ? user : user&.id

    joins(:admin_group_users).where(user: user_id)
  }

  # Subtree needed to render `Tab::Project::Banner` (image,
  # admin/user group membership, species-lists/names/locations
  # counts via the `Tab::Project::*` POROs). `image: :license` is
  # included for the project edit form's `image_ivars` which reads
  # the image's license id.
  def self.banner_includes_tree
    [{ image: :license },
     { admin_group: :users },
     { user_group: :users },
     :species_lists,
     :target_locations,
     :target_names]
  end

  def self.show_includes_tree
    [:aliases,
     { comments: Comment.index_includes_tree },
     { interests: :user },
     :location,
     :observations,
     :project_members,
     :rss_log,
     { species_lists: [:location, :projects, :user] },
     :user] +
      banner_includes_tree
  end

  scope :show_includes, -> { strict_loading.includes(show_includes_tree) }
  # `Project#violations` walks the constraints (incl. `location`); the
  # violations index page also renders the project banner via
  # `add_project_banner`, so the banner subtree is reused here.
  scope :violations_includes, lambda {
    strict_loading.includes(
      *banner_includes_tree,
      :location,
      :rss_log,
      { observations: [:location, :name, :user] }
    )
  }

  # Project handles all of its own logging.
  self.autolog_events = []

  # Various debugging things require all models respond to +text_name+.  Just
  # returns +title+.
  def text_name
    title.to_s
  end

  # Ensure that field_slip_prefix is uppercase and at most 255
  # characters.
  def field_slip_prefix=(val)
    self[:field_slip_prefix] = if val && val.strip != ""
                                 val.strip.upcase[0, 255]
                               end
  end

  # Same as +text_name+ but with id tacked on to make unique.
  def unique_text_name
    string_with_id(text_name)
  end

  # Need these to be compatible with Comment.
  def format_name(_user = nil)
    text_name
  end

  def unique_format_name(_user = nil)
    unique_text_name
  end

  # Is +user+ a member of this Project? Reflects actual user_group
  # membership only — Site Admins (user.admin == true) get no implicit
  # membership; they self-promote via the Administer Project button.
  # See issue #4145.
  def member?(user)
    user && user_group.users.member?(user)
  end

  # Is +user+ an admin for this Project? Reflects actual admin_group
  # membership only — see #member? note about Site Admins.
  def is_admin?(user)
    user && admin_group.users.member?(user)
  end
  alias admin? is_admin?

  # A user trusts this project (allowing project admins to edit their
  # content) only when they are an actual member whose trust_level is
  # not "no_trust". A non-member is NOT trusted — otherwise merely
  # associating their content with a project would hand its admins edit
  # rights without consent. See #4436.
  def trusted_by?(user)
    member = project_members.find_by(user: user)
    member.present? && member.trust_level != "no_trust"
  end

  def can_edit?(user)
    admin?(user)
  end

  def can_edit_content?(user)
    member = project_members.find_by(user: user)
    member&.trust_level == "editing"
  end

  def can_join?(user)
    open_membership && !member?(user)
  end

  def join(user)
    return unless can_join?(user)

    ProjectMember.create!(project: self, user:,
                          trust_level: "editing")
    user_group.add_user(user)
  end

  # Promote +user+ to Project Admin. Adds to user_group and admin_group,
  # and ensures a ProjectMember row exists — defaulting to
  # `trust_level: "editing"` on create, leaving any existing row's
  # trust_level alone. Matches the default produced by the add-member
  # flow. Idempotent. Used by the Site Admin self-promotion action
  # (issue #4145).
  def add_administrator(user)
    ProjectMember.find_or_create_by(project: self, user: user) do |pm|
      pm.trust_level = "editing"
    end
    user_group.add_user(user)
    admin_group.add_user(user)
    log_add_admin(user)
  end

  def can_leave?(user)
    user && user_group.users.member?(user) && user.id != user_id
  end

  # Whether `user` may change whether `obs` is in this project — both
  # adding and removing, since the checkbox that reads this disables in
  # both directions.
  #
  # Membership in the project is the whole test. Entering an observation
  # does not confer control over which projects reference it: an
  # observation is a fact, and the person who stated it does not decide
  # who uses it in their work. They can still delete the observation
  # outright, which is a different thing. See #4932.
  def user_can_change_membership?(_obs, user)
    member?(user)
  end

  # Called from the project show page's render_violations_button, so
  # any per-project work multiplies by the number of projects
  # rendered.
  # Counts via the same per-kind id helpers project_violations uses,
  # not violating_observations.count -- that relation carries
  # includes/order_by/distinct for display, none of which a count
  # needs, and .count would otherwise re-run all of it as a query.
  def count_violations
    return 0 unless constraints?

    Observation.project_violation_ids(self).size
  end

  def constraints?
    start_date || end_date || location ||
      target_names_present? || target_locations_present?
  end

  # A project may be subscribed to when it watches particular taxa in
  # particular places (#5721). A foray, whose constraint is a box and
  # a week, is left out: everyone there knows things are happening.
  def alertable?
    target_names_present? && target_locations_present?
  end

  # Whether this project alerts anyone.
  def alerting?
    alert_recipient_ids.present? && alertable?
  end

  # Whether this project watches the given name: the targets expanded
  # through synonyms and sub-taxa, the way the Updates tab expands
  # them (#5721).
  def alert_matches_name?(name)
    return false unless name && target_names_present?

    expanded_target_name_id_set.include?(name.id)
  end

  # Whether the observation sits in a place and a time this project
  # watches. Matched on the location's name, as its candidate list is.
  def alert_matches_place?(observation)
    return false unless target_locations_present?

    target_location_suffix_match?(observation) &&
      alert_within_dates?(observation)
  end

  # Who hears about a candidate. Nobody until somebody asks: being an
  # admin of a project is not a request to be told what turns up, so
  # each admin subscribes for themselves.
  def alert_recipients
    return User.none if alert_recipient_ids.blank?

    User.where(id: alert_recipient_ids)
  end

  def alerts?(user)
    alert_recipient_ids.include?(user&.id)
  end

  # Idempotent, so a double submit or two tabs cannot subscribe twice
  # or raise.
  def alerts_for(user, wanted)
    ids = alert_recipient_ids - [user.id]
    ids += [user.id] if wanted
    update!(alert_recipient_ids: ids)
  end

  # Memoized: violation_kinds_for calls violates_target_name?/
  # violates_target_location? once per observation, and neither
  # target_names.any? nor target_locations.any? caches its result on
  # an unloaded association -- without this, checking violations for
  # a page of observations re-queries "does this project have any
  # target names/locations" once per observation instead of once per
  # request.
  def target_names_present?
    return @target_names_present if defined?(@target_names_present)

    @target_names_present = target_names.any?
  end

  def target_locations_present?
    return @target_locations_present if defined?(@target_locations_present)

    @target_locations_present = target_locations.any?
  end

  # Check if user has permission to edit a given object.
  def self.can_edit?(obj, user)
    return false unless user
    return true if obj.user_id == user.id

    project_ids = obj_project_ids(obj)
    return false if project_ids.empty?

    user_admin_via_project?(project_ids, user, obj.user)
  end

  def self.obj_project_ids(obj)
    if obj.association(:projects).loaded?
      obj.projects.map(&:id)
    else
      obj.project_ids
    end
  end

  def self.user_admin_via_project?(project_ids, user, owner)
    group_ids = user.user_group_ids
    Project.where(id: project_ids).find_each do |project|
      next unless project.can_edit_content?(owner)
      return true if group_ids.member?(project.admin_group_id)
    end
    false
  end

  # Check if this user is an admin for a project that includes this
  # observation AND whose owner is a member trusting that project.
  # A non-member owner is NOT trusted, so adding their observation to a
  # project can't hand the project's admins power over it. Mirrors the
  # #trusted_by? membership requirement (#4439). Like Project.can_edit?,
  # keep scanning further projects when one doesn't grant.
  def self.admin_power?(observation, user)
    return false unless user
    return false if observation.projects.empty?

    observation.projects.each do |project|
      next unless project.is_admin?(user)

      member = project.project_members.find_by(user: observation.user)
      return true if member.present? && member.trust_level != "no_trust"
    end
    false
  end

  def add_images(imgs)
    imgs.each { |x| add_image(x) }
  end

  def remove_images(imgs)
    imgs.each { |x| remove_image(x) }
  end

  def add_observations(obs)
    obs.each { |x| add_observation(x) }
  end

  def remove_observations(obs)
    obs.each { |x| remove_observation(x) }
  end

  def add_species_lists(lists)
    lists.each { |x| add_species_list(x) }
  end

  def remove_species_lists(lists)
    lists.each { |x| remove_species_list(x) }
  end

  # Add image this project if not already done so.  Saves it.
  def add_image(img)
    insert_project_images([img.id])
    touch
  end

  # Remove image this project. Saves it.
  def remove_image(img)
    return unless images.include?(img)

    images.delete(img)
    touch
  end

  # Add observation (and its owner's images) to this project if not
  # already done so. If the observation was excluded, remove it from the
  # excluded list. Saves it.
  # `unreviewed:` says a coordinator has yet to look at this: true for
  # anything automatic, false for a person adding an observation or a
  # field slip code attaching one (#5853).
  def add_observation(obs, unreviewed: false)
    bulk_add_observations([obs.id], unreviewed: unreviewed)
  end

  # Bulk variant of add_observation, in set-based SQL. Idempotent, and
  # drops any project_excluded_observations rows for these ids.
  #
  # Two writers can add the same observation at once (the observation
  # form and DetectFieldSlipQRJob), so the pluck is only a shortcut: the
  # unique indexes make insert_all skip the other writer's row, via
  # MySQL's ON DUPLICATE KEY (`unique_by:` is unsupported there).
  def bulk_add_observations(obs_ids, unreviewed: false)
    obs_ids = Array(obs_ids).map(&:to_i).uniq
    return 0 if obs_ids.empty?

    project_excluded_observations.where(observation_id: obs_ids).delete_all
    new_obs_ids = obs_ids - project_observations.where(observation_id: obs_ids).
                  pluck(:observation_id)
    return 0 if new_obs_ids.empty?

    insert_project_observations(new_obs_ids, unreviewed: unreviewed)
    insert_project_images(owner_image_ids(new_obs_ids))
    observations.reset
    invalidate_visible_observations_cache!
    touch
    new_obs_ids.size
  end

  def insert_project_observations(obs_ids, unreviewed: false)
    rows = obs_ids.map do |obs_id|
      { project_id: id, observation_id: obs_id, unreviewed: unreviewed }
    end
    ProjectObservation.insert_all(rows)
  end

  def insert_project_images(image_ids)
    return if image_ids.empty?

    rows = image_ids.map { |img_id| { project_id: id, image_id: img_id } }
    ProjectImage.insert_all(rows)
    images.reset
  end

  # Only the observer's photos join a project with their observation.
  def owner_image_ids(obs_ids)
    ObservationImage.joins(:image, :observation).
      where(observation_id: obs_ids).
      where(Image[:user_id].eq(Observation[:user_id])).
      distinct.pluck(:image_id)
  end
  private :insert_project_observations, :insert_project_images,
          :owner_image_ids

  # Remove observation (and its images) from this project. Saves it.
  # Removing one observation of an occurrence removes them all, and drops
  # the occurrence's field slip from this project too. An occurrence's
  # observations are one collection sharing a single project membership,
  # so a membership that stops holding for one cannot hold for the rest,
  # and a slip cannot claim a project its observations have left.
  #
  # Returns the observations actually removed, so callers can report how
  # many moved. See #4932.
  def remove_observation(obs)
    removed = occurrence_members(obs).select { |m| observations.include?(m) }
    return removed if removed.empty?

    removed.each do |member|
      imgs_to_delete(member).each { |img| images.delete(img) }
      observations.delete(member)
    end
    release_field_slip(obs)
    touch
    removed
  end

  # Exclude observation from this project's Updates tab candidate list.
  # If currently in the project, remove it first.
  # A coordinator has looked at what arrived unattended, so it
  # leaves the review queue (#5853).
  def mark_observation_reviewed(obs)
    mark_reviewed([obs.id])
  end

  # Returns how many rows this settled.
  def mark_reviewed(obs_ids)
    ids = Array(obs_ids).map(&:to_i).uniq
    return 0 if ids.empty?

    project_observations.where(observation_id: ids, unreviewed: true).
      update_all(unreviewed: false)
  end

  def exclude_observation(obs)
    remove_observation(obs)
    return if excluded_observations.include?(obs)

    excluded_observations.push(obs)
    touch
  end

  # Un-exclude observation. Does not add it back to the project.
  def unexclude_observation(obs)
    return unless excluded_observations.include?(obs)

    excluded_observations.delete(obs)
    touch
  end

  # Remove observations that were matching this project via `name` as a
  # target (directly, via synonyms, or via sub-taxa of either), but
  # leave any observation whose name is still covered by some other
  # remaining target. Called after the project_target_name record has
  # already been destroyed, so `target_name_ids` reflects the
  # post-removal state.
  def purge_observations_matching_name(name)
    matching_name_ids = expanded_target_name_ids([name.id])
    if target_name_ids.any?
      matching_name_ids -= expanded_target_name_ids(target_name_ids)
    end
    return if matching_name_ids.empty?

    # Don't pluck into Ruby — a broad genus target could produce tens
    # of thousands of ids. Use a subquery relation for both deletions.
    matching_obs = Observation.where(name_id: matching_name_ids)
    observations.where(id: matching_obs).
      find_each { |obs| remove_observation(obs) }
    project_excluded_observations.
      where(observation_id: matching_obs).delete_all
  end

  def imgs_to_delete(obs)
    imgs = obs.images.select { |img| img.user_id == obs.user_id }
    return imgs if imgs.none?

    # Do not delete images which are attached to other observations
    # still attached to this project.
    leave_these_img_ids = Image.connection.select_values(
      arel_select_leave_these_img_ids(obs, imgs).to_sql
    ).map(&:to_i)
    imgs.reject { |img| leave_these_img_ids.include?(img.id) }
  end

  # NOTE: Arel is definitely more efficient than AR for this join.
  def arel_select_leave_these_img_ids(obs, imgs)
    img_ids = imgs.map(&:id)

    ObservationImage.arel_table.join(ProjectObservation.arel_table).on(
      ObservationImage[:image_id].in(img_ids).and(
        ObservationImage[:observation_id].not_eq(obs.id).and(
          ObservationImage[:observation_id].eq(
            ProjectObservation[:observation_id]
          )
        ).and(ProjectObservation[:project_id].eq(id))
      )
    ).project(ObservationImage[:image_id])
  end

  # Add species_list to this project if not already done so.  Saves it.
  def add_species_list(spl)
    return if species_lists.include?(spl)

    species_lists.push(spl)
    touch
  end

  # Remove species_list from this project. Saves it.
  def remove_species_list(spl)
    return unless species_lists.include?(spl)

    species_lists.delete(spl)
    touch
  end

  # Add target name to this project if not already present.
  def add_target_name(name)
    project_target_names.find_or_create_by!(name: name)
    @target_names_present = true
    invalidate_expanded_target_name_id_set!
    touch
  rescue ActiveRecord::RecordNotUnique
    # Already exists, no-op -- a concurrent insert raced this one, but
    # the target name exists either way.
    @target_names_present = true
    invalidate_expanded_target_name_id_set!
  end

  # Remove target name from this project. Also removes observations
  # matching this name (including synonyms) from both the project's
  # observations and its excluded_observations lists.
  def remove_target_name(name)
    record = project_target_names.find_by(name: name)
    return unless record

    record.destroy
    purge_observations_matching_name(name)
    remove_instance_variable(:@target_names_present) if
      defined?(@target_names_present)
    invalidate_expanded_target_name_id_set!
    touch
  end

  # Add target location to this project if not already present.
  def add_target_location(location)
    project_target_locations.find_or_create_by!(location: location)
    @target_locations_present = true
    invalidate_target_location_names!
    touch
  rescue ActiveRecord::RecordNotUnique
    # Already exists, no-op -- a concurrent insert raced this one, but
    # the target location exists either way.
    @target_locations_present = true
    invalidate_target_location_names!
  end

  # Remove target location from this project.
  def remove_target_location(location)
    record = project_target_locations.find_by(location: location)
    return unless record

    record.destroy
    remove_instance_variable(:@target_locations_present) if
      defined?(@target_locations_present)
    invalidate_target_location_names!
    touch
  end

  # Does this project have any target names or target locations?
  def has_targets?
    project_target_names.any? || project_target_locations.any?
  end

  # Observations matching target names (with synonyms / sub-taxa)
  # AND within target locations, then further constrained by the
  # project's date range and (when set) bounding box. When only one
  # kind of target is set, matches on that alone. The date and bbox
  # filters mirror the violations-page rule so an obs is a candidate
  # iff it would NOT be a violation if added. See
  # Observation.project_candidates for the per-kind logic.
  def candidate_observations
    Observation.project_candidates(self)
  end

  private

  # Same expansion rule as Observation.project_candidate_name_ids:
  # each given name plus its synonyms plus sub-taxa of both.
  def expanded_target_name_ids(name_ids)
    return [] if name_ids.empty?

    Lookup::Names.new(name_ids,
                      include_synonyms: true,
                      include_subtaxa: true).ids
  end

  public

  # OR clause: location.name LIKE '%, <target>' OR = '<target>'
  # Public: also called from Observation.project_violations (the
  # target_location violation check) and
  # Observation.project_candidate_location_ids.
  def location_suffix_conditions
    tbl = Location.arel_table
    target_location_names.map do |name|
      escaped = self.class.sanitize_sql_like(name)
      tbl[:name].matches("%, #{escaped}").
        or(tbl[:name].eq(name))
    end.reduce(:or)
  end

  # Same shape as `location_suffix_conditions` but against
  # `observations.where` (used when an obs has no location_id).
  def where_suffix_conditions
    tbl = Observation.arel_table
    target_location_names.map do |name|
      escaped = self.class.sanitize_sql_like(name)
      tbl[:where].matches("%, #{escaped}").
        or(tbl[:where].eq(name))
    end.reduce(:or)
  end

  delegate :count, to: :candidate_observations, prefix: true

  # Candidate observations not already in the project and not excluded.
  # Used for the default Updates tab list and its badge count.
  def new_candidate_observations
    Observation.project_new_candidates(self)
  end

  delegate :count, to: :new_candidate_observations,
                   prefix: true, allow_nil: false

  # What the review page lists: candidates waiting to be added,
  # and members nobody has looked at (#5853). The number on the
  # tab counts both.
  def review_queue_observations
    Observation.project_review_queue(self)
  end

  delegate :count, to: :review_queue_observations,
                   prefix: true, allow_nil: false

  def self.find_by_title_with_wildcards(str)
    find_using_wildcards("title", str)
  end

  ##############################################################################
  #
  #  :section: Logging
  #
  ##############################################################################

  def log_create
    do_log(:log_project_created, true)
  end

  def log_update
    do_log(:log_project_updated, true)
  end

  def log_destroy
    do_log(:log_project_destroyed, true)
  end

  def log_add_member(user)
    do_log(:log_project_added_member, true, user)
  end

  def log_remove_member(user)
    do_log(:log_project_removed_member, false, user)
  end

  def log_add_admin(user)
    do_log(:log_project_added_admin, false, user)
  end

  def log_remove_admin(user)
    do_log(:log_project_removed_admin, false, user)
  end

  def do_log(tag, touch, user = nil)
    args = { touch: touch }
    args[:name] = user.login if user
    if tag == :log_project_destroyed
      orphan_log(tag, args)
    else
      log(tag, user: current_user, **args)
    end
  end

  ##############################################################################
  #
  #  :section: Callbacks
  #
  ##############################################################################

  # When deleting a project, "orphan" its unpublished drafts and remove the
  # user groups.
  def orphan_drafts
    drafts = NameDescription.where(
      source_type: NameDescription.source_types[:project], project_id: id
    ) + LocationDescription.where(
      source_type: LocationDescription.source_types[:project], project_id: id
    )
    orphan_each_draft(drafts)
    # Refetch as fresh (non-strict_loading) records so destroy can
    # cascade through the user_group_users / description joins
    # without lazy-load violations.
    UserGroup.find_by(id: user_group_id)&.destroy
    UserGroup.find_by(id: admin_group_id)&.destroy
  end

  def orphan_each_draft(drafts)
    drafts.each do |d|
      d.source_type = :source
      d.admin_groups.delete(admin_group)
      d.writer_groups.delete(admin_group)
      d.reader_groups.delete(user_group)
      d.save
    end
  end

  def where
    location ? location.name : ""
  end

  # place_name/place_name= come from HasPlaceName. Project has no
  # free-text `where` storage (just the derived getter above), so
  # `place_name=` overrides the concern's default to skip the
  # where-fallback and only ever assign (or clear) +location+.
  def place_name=(place_name)
    self.location = Location.place_name_to_location(place_name, current_user)
  end

  def location_count
    obs_locs = Location.joins(:observations).
               merge(visible_observations).select(:id)
    Location.where(id: obs_locs).
      or(Location.where(id: target_location_ids)).
      distinct.count
  end

  def count_collections(name)
    observations.where(name:).count
  end

  VIOLATION_KINDS = [:date, :bbox, :target_name, :target_location].freeze

  # One entry per offending observation, with the set of violation
  # kinds that apply. Sorted alphabetically by obs.name.sort_name so
  # repeated runs render in a stable order. (Each violation Struct is
  # `[obs, kinds]`, where `kinds` is a subset of VIOLATION_KINDS.)
  Violation = Struct.new(:obs, :kinds)

  def violations
    violations_for(violating_observations)
  end

  # Ordered relation of every observation violating at least one
  # configured constraint. Unpaginated. A caller that only needs one
  # page should paginate this directly instead of loading every
  # violation into Ruby first.
  def violating_observations
    Observation.project_violations(self)
  end

  # Builds `Violation` structs (obs + kinds) for a collection of
  # observations already known to violate a constraint, e.g. a page
  # of `violating_observations`. Skips any observation
  # `violation_kinds_for` doesn't agree is a violation.
  def violations_for(observations)
    observations.filter_map do |obs|
      kinds = violation_kinds_for(obs)
      next if kinds.empty?

      Violation.new(obs, kinds)
    end
  end

  # Returns the kinds of violation that apply to the given observation
  # (subset of VIOLATION_KINDS). Empty if the observation passes all
  # configured constraints.
  def violation_kinds_for(observation)
    kinds = []
    kinds << :date if violates_date_range?(observation)
    kinds << :bbox if violates_location?(observation)
    kinds << :target_name if violates_target_name?(observation)
    kinds << :target_location if violates_target_location?(observation)
    kinds
  end

  ##############################################################################
  #
  #  :section: queries re related Observations
  #
  ##############################################################################

  # Observations excluding non-primary members of multi-obs occurrences.
  #
  # The underlying `exclude_non_primary` scope's LEFT OUTER JOIN/OR
  # predicate can't be served from the `(project_id, observation_id)`
  # index, so on big projects the dedup scan runs 0.3-1.7s -- and
  # every show-page widget invokes it separately. Pluck the visible
  # IDs once per Project instance and let every downstream query use
  # a flat PK lookup. Mutators call
  # `invalidate_visible_observations_cache!` to keep the memo
  # consistent.
  def visible_observations
    Observation.where(id: visible_observation_ids)
  end

  def visible_observation_ids
    @visible_observation_ids ||=
      observations.exclude_non_primary.pluck(:id)
  end

  # Wired as `after_add` / `after_remove` on the `observations`
  # association, so the splat absorbs the record-arg that AR passes.
  # Also called directly from `bulk_add_observations`, which uses
  # `ProjectObservation.insert_all` and so bypasses the callbacks.
  def invalidate_visible_observations_cache!(*)
    @visible_observation_ids = nil
  end

  def out_of_range_observations
    if start_date.nil? && end_date.nil?
      # performant query that returns empty ActiveRecord_Relation
      # (gps_hidden column has null: false)
      visible_observations.where(gps_hidden: nil)
    elsif start_date.nil?
      visible_observations.where(Observation[:when] > end_date)
    elsif end_date.nil?
      visible_observations.where(Observation[:when] < start_date)
    else
      visible_observations.where(Observation[:when] > end_date).
        or(visible_observations.where(Observation[:when] < start_date))
    end
  end

  def in_range_observations
    if start_date.nil? && end_date.nil?
      visible_observations
    elsif start_date.nil?
      visible_observations.where(Observation[:when] <= end_date)
    elsif end_date.nil?
      visible_observations.where(Observation[:when] >= start_date)
    else
      visible_observations.where(Observation[:when] <= end_date).
        and(visible_observations.where(Observation[:when] >= start_date))
    end
  end

  def violates_constraints?(observation)
    violation_kinds_for(observation).any?
  end

  def violates_location?(observation)
    return false if location.blank?

    !location.found_here?(observation)
  end

  # Ruby 3.4 (and 3.0+) handles beginless/endless ranges in
  # `Range#cover?` correctly — `(start..nil).cover?(date)`,
  # `(nil..end).cover?(date)`, and `(...).cover?(nil)` all return
  # the right boolean without raising. Verified locally; see Copilot
  # review on PR #4182.
  def violates_date_range?(observation)
    !covers_date?(observation.when)
  end

  def covers_date?(date)
    return true if start_date.nil? && end_date.nil?

    (start_date..end_date).cover?(date)
  end

  # The date itself when the project's range covers it, else the nearer
  # end of the range.
  def nearest_covered_date(date)
    return date if covers_date?(date)

    start_date && date < start_date ? start_date : end_date
  end

  # Target-name violation: project has a non-empty target_names list
  # AND the observation's name (with synonyms and sub-taxa expansion,
  # matching candidate_observations) is not in it.
  def violates_target_name?(observation)
    return false unless target_names_present?

    expanded_target_name_id_set.exclude?(observation.name_id)
  end

  # Target-location violation: project has a non-empty target_locations
  # list AND no target's name is a comma-suffix (or exact) match of
  # the obs's location name (or `where`, when there's no location).
  # GPS overlap with a target_location does NOT satisfy the rule.
  def violates_target_location?(observation)
    return false unless target_locations_present?

    !target_location_suffix_match?(observation)
  end

  def target_location_suffix_match?(observation)
    name = if observation.location_id
             observation.location&.name
           else
             observation.where
           end
    return false if name.blank?

    target_location_names.any? do |tl_name|
      name == tl_name || name.end_with?(", #{tl_name}")
    end
  end

  # Memoized: project's target_names with synonyms + sub-taxa expanded
  # into a Set of name_ids, for violates_target_name?'s per-obs
  # membership test. Reads via project_target_names.pluck, not the
  # target_names association -- that association may already be
  # loaded on a strict_loading Project, and resetting/reloading it
  # here to pick up the change would make a later access raise
  # ActiveRecord::StrictLoadingViolationError instead of reusing it.
  def expanded_target_name_id_set
    @expanded_target_name_id_set ||=
      expanded_target_name_ids(project_target_names.pluck(:name_id)).to_set
  end

  # add_target_name/remove_target_name call this so a Project
  # instance that already memoized the expanded set doesn't keep
  # using a stale one after the target_names it's built from changed.
  def invalidate_expanded_target_name_id_set!
    remove_instance_variable(:@expanded_target_name_id_set) if
      defined?(@expanded_target_name_id_set)
  end

  # Same reasoning as expanded_target_name_id_set above: reads via
  # project_target_locations, not the target_locations association,
  # so add_target_location/remove_target_location updating the join
  # table directly doesn't leave a caller's already-loaded
  # target_locations stale. location_suffix_conditions/
  # where_suffix_conditions always see the current list, with no
  # invalidation call needed on the mutator side.
  def target_location_names
    @target_location_names ||=
      project_target_locations.joins(:location).pluck(Location[:name])
  end

  # add_target_location/remove_target_location call this so a
  # Project instance that already memoized the name list doesn't
  # keep using a stale one after the target_locations it's built
  # from changed.
  def invalidate_target_location_names!
    remove_instance_variable(:@target_location_names) if
      defined?(@target_location_names)
  end

  def trackers
    FieldSlipJobTracker.where(prefix: field_slip_prefix)
  end

  def can_add_field_slip?(user)
    member?(user) || can_join?(user)
  end

  # Associate previously-orphaned field slips (no project) whose code
  # matches this project's prefix, restricted to slips whose owner is
  # already a member — so adding a prefix can't silently claim a
  # non-member's field slips and hand admins edit rights over them.
  # Returns the slips actually adopted. Idempotent. See #4436.
  #
  # Adoption also brings the slip's observations into the project, and
  # declines any slip whose observations don't meet the constraints —
  # both halves of "a slip's project implies its observations are in that
  # project". See #4932.
  def adopt_matching_field_slips
    prefix = field_slip_prefix
    return [] if prefix.blank?

    FieldSlip.orphaned_with_code_prefix(prefix).select do |slip|
      next false unless FieldSlip.prefix_for_code(slip.code) == prefix
      next false unless member?(slip.user)
      next false if slip_violates_constraints?(slip)

      slip.update_column(:project_id, id)
      adopt_slip_observations(slip)
      true
    end
  end

  def alias_data(target)
    @target_aliases ||= target_aliases(target.class)
    @target_aliases[target.id] || []
  end

  def check_for_alias(str, target_type)
    project_alias = aliases.find_by(name: str, target_type:)
    return str unless project_alias

    project_alias.target.format_name
  end

  private ###############################

  # An observation on its own when it has no occurrence.
  #
  # Re-queried rather than walked through `obs.occurrence.observations`:
  # callers reach this from strict-loading scopes, and `imgs_to_delete`
  # needs each member's images, which that association won't lazily load.
  def occurrence_members(obs)
    return [obs] unless obs.occurrence_id

    Observation.where(occurrence_id: obs.occurrence_id).includes(:images).to_a
  end

  # Queried by id for the same strict-loading reason as
  # `occurrence_members`. `update_all` matches the callback-free
  # `update_column` this replaced.
  def release_field_slip(obs)
    return unless obs.occurrence_id

    slip_id = Occurrence.where(id: obs.occurrence_id).pick(:field_slip_id)
    return unless slip_id

    FieldSlip.where(id: slip_id, project_id: id).update_all(project_id: nil)
  end

  # A slip whose observations don't meet this project's constraints was
  # used outside the project's context — a spare slip, a mis-scanned
  # code, a foray slip used months later. Claiming it would put a
  # constraint-violating observation in the project, which only an admin
  # may do, and would assert a membership nobody chose.
  def slip_violates_constraints?(slip)
    slip_observations(slip).any? { |obs| violates_constraints?(obs) }
  end

  def adopt_slip_observations(slip)
    slip_observations(slip).each { |obs| add_observation(obs) }
  end

  def slip_observations(slip)
    slip.occurrence&.observations || []
  end

  def target_aliases(target_type)
    aliases.
      where(target_type:).
      order(:name).
      each { |project_alias| project_alias.project = self }.
      group_by(&:target_id)
  end

  # An undated observation is inside any window: a project watching
  # for a rare observation wants to hear about one whose date nobody
  # gave.
  def alert_within_dates?(observation)
    seen = observation.when
    return true if seen.blank?
    return false if start_date && seen < start_date
    return false if end_date && seen > end_date

    true
  end

  # Guarded, since a `select` that leaves the column out gives an
  # instance with no attribute to initialize.
  def ensure_alert_recipient_ids_initialized
    self.alert_recipient_ids ||= [] if has_attribute?(:alert_recipient_ids)
  end
end
