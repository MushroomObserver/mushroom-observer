# frozen_string_literal: true

# Encapsulates a single user's iNatImport
#
# == Attributes
#
#  user::                  user who initiated the iNat import
#  state::                 state of the import
#  ended_at::              when the job was Done
#  token::                 token used to validate request; can be a code,
#                          authorization token, or JWT
#                          depending on the state of the import
#                          https://www.inaturalist.org/pages/api+reference#authorization_code_flow
#  inat_ids::              string of id's of iNat obss to be imported
#  inat_username::         iNat login of user whose obss are being imported
#                          Appended to iNat API query in order to generally
#                          an MO user from importing someone else's iNat obss
#  import_all:             whether to import all of user's relevant iNat obss
#  importables::           observations queued for the *current* job run; reset
#                          by the job from the iNat API total_results on start.
#                          Used by estimated_remaining_time.
#  total_importables::     estimated count recorded at confirm time; stable
#                          across re-runs (job only sets it as a fallback if
#                          blank). Used by total_expected_time for the ETA.
#                          Differs from importables when the API count diverges
#                          from the confirm-step estimate (result set changed
#                          between confirm and import).
#  imported_count::        running count of iNat obss imported in associated job
#  response_errors::       string of newline-separated error messages
#  total_imported_count::  historical count of iNat obss imported by this user
#  total_seconds::         all-time seconds this user spent importing iNat obss
#  avg_import_time         user's historical seconds per import
#  last_obs_start          when started importing a single iNat obs
#                          reset in InatImportsController#authorization_response
#                          and in Job after each observation import
#  cancel/canceled::       Did the user requested canceling the Job
#  create_skeletons::      Import-others only: import another user's
#                          unlicensed iNat obss as placeholder skeletons
#  skeleton_imported_count:: skeletons imported by the associated job
#
# == Class Methods
#  super_importers         users who can import other users' iNat obss
#  super_importer?         is a given user a super_importer?

# == Methods
#  total_expected_time     total expected time for associated Job
#  last_obs_elapsed_time   time spent importing a single iNat obs
#  adequate_constraints?   enough constraints on which observations to import?
#
#
class InatImport < ApplicationRecord
  # Not an AbstractModel subclass -- that would also pull in RSS-log
  # autologging and user-contribution callbacks this import-tracking
  # record has no use for. OrderingScopes is a self-contained concern
  # (no callbacks), so it's included directly to get `order_by` for
  # Query::InatImports' sorting.
  include AbstractModel::OrderingScopes

  # `ApplicationController::Indexes#set_index_view_ivars` calls this
  # unconditionally on any model wired onto the generic index
  # pipeline. Not pulled in by `OrderingScopes` -- it's an
  # `AbstractModel` class method, replicated here with the same
  # default every `AbstractModel` subclass gets.
  def self.type_tag
    name.underscore.to_sym
  end

  alias_attribute :canceled, :cancel # for readability, e.g., job.canceled?

  enum :state, {
    Unstarted: 0,
    # waiting for User to authorize MO to access iNat data
    Authorizing: 1,
    # trading iNat authorization code for an authentication token
    Authenticating: 2,
    Importing: 3,
    Done: 4
  }

  # Whether to stamp the MO link back onto the source iNat observation.
  # `default` defers to the environment (skip in development, write back
  # in production); admins can override per import via `skip`/`force`.
  enum :writeback, {
    default: 0,
    skip: 1,
    force: 2
  }, prefix: true

  belongs_to :user
  # Target project for the import's project/field-slip standardization
  # (#5259); blank for ordinary user-driven imports.
  belongs_to :project, optional: true
  has_many :observations, dependent: :nullify

  include NormalizesInatUsername

  serialize :log, type: Array, coder: YAML
  serialize :date_missing_inat_ids, coder: JSON
  serialize :license_added_inat_ids, coder: JSON
  serialize :constraint_violation_obs_ids, coder: JSON
  serialize :unlicensed_image_events, coder: JSON
  serialize :unlicensed_inat_ids, coder: JSON

  after_update_commit lambda { |inat_import|
    html = ApplicationController.renderer.render(
      Views::Controllers::InatImports::Status.new(inat_import: inat_import)
    )
    Turbo::StreamsChannel.broadcast_replace_to(
      [inat_import.user, :inat_import],
      target: "inat_import_#{inat_import.id}",
      html: html
    )
  }
  after_initialize :ensure_response_errors_initialized

  # Expected average import time if no user has ever imported anything
  # (Only gets used once.)
  BASE_AVG_IMPORT_SECONDS = 15

  # Hard cap on observations imported per InatImport run.
  MAX_IMPORTABLE = 2_500

  # An import stuck in Importing state longer than this is assumed to have
  # crashed. Must match the schedule in config/recurring.yml.
  STUCK_THRESHOLD = 3.minutes

  scope :order_by_default, -> { order_by(::Query::InatImports.default_order) }

  # Filters the index to one owner's imports -- Query::InatImports'
  # `by_users` query_attr. Same body as AbstractModel::Scopes#by_users;
  # hand-written here since InatImport doesn't include that concern.
  scope :by_users, lambda { |users|
    ids = Lookup::Users.new(users).ids
    where(user: ids)
  }

  # The record a project's automatic imports reuse, which is what
  # tells a project admin turning them off whether one is running.
  # Told from an import they start by hand by having no iNat
  # username of its own (#5853), and from an import of the records a
  # foray Observation cites (Inat::CitedImport) by listing no iNat ids.
  scope :automatic_for, lambda { |project|
    where(project_id: project, inat_username: nil,
          import_others: true, inat_ids: [nil, ""])
  }

  scope :running, -> { where(state: "Importing") }

  scope :stuck, lambda {
    where(state: "Importing", ended_at: nil).
      where(updated_at: ...STUCK_THRESHOLD.ago)
  }

  # An import that never completed the OAuth authorization handshake is
  # assumed abandoned after this long. Generous on purpose — a user won't
  # take an hour to authorize on iNat, but might take a couple of minutes.
  ABANDONED_THRESHOLD = 1.hour

  scope :abandoned, lambda {
    where(state: %w[Authorizing Authenticating]).
      where(updated_at: ...ABANDONED_THRESHOLD.ago)
  }

  # Are there enough constraints on which observations to import?
  # See also InatImportsController::Validators#adequately_constrained?
  # Need to make sure that the iNat API query has enough constrains so
  # that we don't import too many observations or, even worse,
  # all observations of all users.
  def adequate_constraints?
    return inat_username.present? unless import_others

    # Not-own superimporter: safe only if scoped to a username, a
    # specific ID list, or a URL query. Without any of these, import_all
    # would fetch all fungal/slime-mold observations across all iNat users.
    inat_username.present? || inat_ids.present? || inat_url.present?
  end

  # The record the ten-minute cycle reuses for a project, told from
  # an import a person started by its having no iNat account of its
  # own. What it brings in arrives with nobody watching, so it
  # arrives unreviewed (#5853).
  def automatic?
    inat_username.blank? && import_others?
  end

  def job_pending?
    %w[Authenticating Importing].include?(state)
  end

  # True if stuck in Importing state with no recent activity.
  # updated_at is touched after every observation import, so
  # no update in longer than STUCK_THRESHOLD indicates a crashed worker.
  def stuck?
    Importing? && ended_at.nil? && updated_at < STUCK_THRESHOLD.ago
  end

  def add_ignored_obs(reason, inat_id: nil)
    case reason
    when :not_importable   then increment!(:ignored_not_importable_count)
    when :date_missing     then append_date_missing(inat_id)
    when :already_imported then increment!(:ignored_already_imported_count)
    when :unlicensed       then append_unlicensed(inat_id)
    else raise(ArgumentError.new("Unknown ignored reason: #{reason.inspect}"))
    end
  end

  def add_license_added_obs(inat_id:)
    reload
    update!(license_added_inat_ids: license_added_inat_ids + [inat_id])
  end

  # Serialized-JSON columns are NULL until first written.
  def constraint_violation_obs_ids
    super || []
  end

  def unlicensed_image_events
    super || []
  end

  def unlicensed_inat_ids
    super || []
  end

  # An observation the standardizer kept out of the target project
  # because it violates the project's constraints (#5259). The inline
  # pass and a later slip-attach reconcile can both record the same
  # observation, so appends are deduplicated.
  def add_constraint_violation_obs(obs_id)
    reload
    return if constraint_violation_obs_ids.include?(obs_id)

    update!(constraint_violation_obs_ids:
      constraint_violation_obs_ids + [obs_id])
  end

  # One imported observation whose photo(s) were skipped for lacking an
  # iNat license -- recorded with the details needed to review the
  # pattern (who, which license choice).
  def add_unlicensed_image_event(inat_id:, login:, license_code:, count:)
    reload
    event = { "inat_id" => inat_id, "login" => login,
              "license_code" => license_code, "count" => count }
    update!(unlicensed_image_events: unlicensed_image_events + [event])
  end

  # MAX_IMPORTABLE bounds one run. A project's import limit is what the
  # project allows altogether, so it is read against what this record
  # has ever brought in: a project's automatic import resumes across
  # cycles, each cycle a run with its own counters (#5416).
  def reached_import_cap?
    return true if imported_count.to_i >= MAX_IMPORTABLE

    limit = project_import_limit
    limit.present? && total_imported_count.to_i >= limit
  end

  # This run will never import more than MAX_IMPORTABLE, regardless of how
  # many observations are actually available.
  def capped_total_importables
    [total_importables.to_i, MAX_IMPORTABLE].min
  end

  # Observations beyond MAX_IMPORTABLE that a single run of this size
  # won't import. 0 when count is at or under the cap.
  def self.excess_over_cap(count)
    [count.to_i - MAX_IMPORTABLE, 0].max
  end

  # url for re-filling the import form "search URL" field
  def reimport_url
    original_inat_url.presence ||
      # Records predating presence column lack an original_inat_url
      # So rebuild a best-effort UI URL
      legacy_reimport_url
  end

  def ignored_total_count
    ignored_not_importable_count +
      ignored_date_missing_count +
      ignored_already_imported_count +
      ignored_unlicensed_count
  end

  def add_response_error(error)
    msg = if error.is_a?(::RestClient::Response)
            error.body
          elsif error.is_a?(String)
            error
          else
            error.message
          end
    self.response_errors += "#{msg}\n"
    save
  end

  # Whether an import under this record stamps the MO link back onto
  # the source iNat observation. The `default` setting defers to the
  # environment, and an unattended pass reads the same answer: the
  # service credential it would mint exists to write that link, so
  # where no link is written there is nothing to mint it for.
  def writes_back?
    return self.class.writes_back_by_default? if writeback_default?

    writeback_force?
  end

  def self.writes_back_by_default?
    !Rails.env.development?
  end

  # Users who can import others users' iNat observations
  def self.super_importers
    Project.find_by(title: "SuperImporters").user_group.users
  end

  def self.super_importer?(user)
    super_importers.include?(user)
  end

  # Total expected time for associated Job, in seconds.
  # Based on number of importable observations and user's historical
  # average import time.
  # If user has no import history, use system-wide average import time.
  # If no system-wide history, use BASE_AVG_IMPORT_SECONDS.
  def total_expected_time
    capped_total_importables * initial_avg_import_seconds
  end

  def initial_avg_import_seconds
    if user_import_history?
      personal_initial_avg_import_seconds
    elsif system_import_history?
      system_initial_avg_import_seconds
    else
      BASE_AVG_IMPORT_SECONDS
    end
  end

  def reset_last_obs_start
    update(last_obs_start: Time.now.utc)
  end

  def last_obs_elapsed_time
    return 0 unless last_obs_start

    Time.now.utc - last_obs_start
  end

  def elapsed_time
    return 0 unless started_at

    end_time = Done? && ended_at ? ended_at : Time.zone.now
    (end_time - started_at).to_i
  end

  def estimated_remaining_time
    return 0 if Done?
    return nil unless capped_total_importables.positive? && started_at
    return total_expected_time if processed_count.zero?

    [extrapolated_remaining_time, 0].max
  end

  # Observations this run has finished with, imported or not. The total
  # it is measured against counts every observation iNat will return, so
  # the queue has to shrink by skips too: a run that skips most of what
  # it fetches (a re-run, where already_imported carries the page)
  # otherwise shows no progress and holds its opening estimate until it
  # ends.
  def processed_count
    imported_count.to_i + ignored_total_count.to_i
  end

  # Skips shrink the queue but do not set the pace. A skip is an
  # ExternalLink lookup and an import is a round trip with photos, so
  # dividing the whole elapsed time by everything processed would price
  # the imports still to come at the speed of skipping. avg_import_time
  # is a moving average updated only when an obs imports, which is the
  # rate the observations left are going to cost.
  def observed_import_seconds
    return initial_avg_import_seconds unless avg_import_time.to_f.positive?

    avg_import_time
  end

  # Uses the capped total, not the raw estimate -- this run imports at
  # most MAX_IMPORTABLE however many are available.
  def extrapolated_remaining_time
    remaining = [capped_total_importables - processed_count, 0].max
    (remaining * observed_import_seconds).round
  end

  #########

  private

  # A flat ceiling on what one project may take in, all-time, rather
  # than a number the project sets for itself (#5853). An import with
  # no project is a person importing their observations and is not
  # capped.
  def project_import_limit
    return nil if project_id.blank?

    Inat::Constants::IMPORT_CAP
  end

  def user_import_history?
    InatImport.where(user: user).sum(:total_imported_count).to_i.positive?
  end

  def personal_initial_avg_import_seconds
    scope = InatImport.where(user: user)
    scope.sum(:total_seconds) / scope.sum(:total_imported_count)
  end

  def system_import_history?
    InatImport.sum(:total_imported_count).to_i.positive?
  end

  def system_initial_avg_import_seconds
    InatImport.sum(:total_seconds) / InatImport.sum(:total_imported_count)
  end

  def ensure_response_errors_initialized
    self.response_errors ||= ""
    self.date_missing_inat_ids ||= []
    self.license_added_inat_ids ||= []
  end

  # inat_url is stored as a normalized query string with no record of
  # which iNat host it came from; assume the UI host, since that's what
  # every reimport link produced before original_inat_url existed.
  def legacy_reimport_url
    return nil if inat_url.blank?

    "#{Inat::Constants::SITE}/observations?#{inat_url}"
  end

  def append_date_missing(inat_id)
    reload
    self.ignored_date_missing_count = ignored_date_missing_count + 1
    self.date_missing_inat_ids = date_missing_inat_ids + [inat_id].compact
    save!
  end

  def append_unlicensed(inat_id)
    reload
    self.ignored_unlicensed_count = ignored_unlicensed_count + 1
    self.unlicensed_inat_ids = unlicensed_inat_ids + [inat_id].compact
    save!
  end
end
