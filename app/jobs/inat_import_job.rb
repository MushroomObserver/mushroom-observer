# frozen_string_literal: true

require "English"

class InatImportJob < ApplicationJob
  attr_accessor :inat_import

  include Inat::Constants

  queue_as :default

  # Maximum observations imported per job. Keeps individual jobs short
  # (~1 min at ~0.6s/obs) so SolidQueue stays responsive. When a batch
  # fills, a continuation job is enqueued automatically.
  BATCH_SIZE = 10

  delegate :canceled?, to: :inat_import
  delegate :inat_username, to: :inat_import
  delegate :token, to: :inat_import
  delegate :user, to: :inat_import

  # id_above: iNat observation ID cursor — 0 for the first job,
  #   last_import_id of the previous batch for continuations.
  # continuation: true skips auth + state init (already done by first job).
  # single_batch: true records where the walk reached instead of
  #   enqueueing a continuation, which is how a project's automatic
  #   import takes one batch a cycle (#5416).
  # An import mails nobody about what it brings in: whoever ran it
  # knows, and iNaturalist told a watching project there (#5721). The
  # rows are written all the same -- a watched name arriving is what a
  # later move off it reads as activity on (#5705).
  def perform(inat_import, id_above: 0, continuation: false,
              single_batch: false)
    @single_batch = single_batch
    create_ivars(inat_import)
    prepare_first_job unless continuation
    ProjectAlert::Collector.around(mail: false) do
      import_requested_observations(id_above: id_above,
                                    continuation: continuation)
    end
  rescue StandardError => e
    log("Error occurred: #{e.message}")
    inat_import.add_response_error(e)
  # Intentional: catch non-StandardError exceptions so they are logged
  # and recorded on the import record rather than silently lost.
  rescue Exception => e # rubocop:disable Lint/RescueException
    # Re-raise shutdown signals so the worker shuts down cleanly.
    # ensure still runs during unwinding; the $ERROR_INFO check below skips
    # safe_done so the record stays Importing and the recovery job cleans it up.
    raise if non_rescuable?(e)

    log("Unexpected error: #{e.message}")
    inat_import&.add_response_error(e.message)
  ensure
    # Skip safe_done on shutdown signals: leave the record in Importing state
    # so SolidQueue can requeue the job. The recovery job will finalize it
    # if the worker is killed before the job can be retried.
    # Also skip when a continuation job was enqueued — that job calls done.
    safe_done unless non_rescuable?($ERROR_INFO) || @continuation_enqueued
  end

  private

  def create_ivars(inat_import)
    @inat_import = inat_import
    log_step(
      "InatImportJob #{inat_import.id} started, user: #{user.id}"
    )
  end

  # Auth, own-obs verification, and username persist — first job only;
  # continuations inherit all three from the job that enqueued them.
  def prepare_first_job
    authenticate
    @authorized_login = fetch_inat_logged_in_user
    log("inat_logged_in_user: #{@authorized_login}")
    ensure_not_importing_others
    record_authorized_login
  end

  def authenticate
    token_service = Inat::APIToken.new(
      app_id: APP_ID, site: SITE,
      redirect_uri: REDIRECT_URI,
      secret: APP_SECRET
    )
    token = token_service.obtain_api_token(inat_import.token)
    inat_import.update(token: token)
    log("Obtained iNat API token")
  end

  # Prevent MO users from importing other users' iNat observations,
  # unless they are super importers.
  def ensure_not_importing_others
    return log("Skipped own-obs check (SuperImporter)") if super_importer?
    # casecmp: records saved before inat_username was normalized to
    # lowercase can still hold the login with different case.
    return if @authorized_login.to_s.casecmp?(inat_username.to_s)

    wrong_inat_user_error(@authorized_login)
  end

  def super_importer?
    InatImport.super_importer?(user)
  end

  def wrong_inat_user_error(inat_logged_in_user)
    raise(:inat_wrong_user.t(inat_username: inat_username,
                             inat_logged_in_user: inat_logged_in_user))
  end

  # https://api.inaturalist.org/v1/docs/#!/Users/get_users_me
  def fetch_inat_logged_in_user
    response = Inat::APIRequest.new(token).request(path: "users/me")
    JSON.parse(response.body)["results"].first["login"]
  rescue RestClient::Unauthorized, RestClient::ExceptionWithResponse => e
    raise("iNat API user request failed: #{e.message}")
  end

  def import_requested_observations(id_above:, continuation:)
    unless continuation
      inat_import.update(state: "Importing", started_at: Time.zone.now,
                         ignored_not_importable_count: 0,
                         ignored_date_missing_count: 0,
                         ignored_already_imported_count: 0,
                         ignored_unlicensed_count: 0,
                         unlicensed_inat_ids: [],
                         skeleton_imported_count: 0)
      return log("No observations requested") unless observations_requested?
    end

    parser = build_parser(id_above)
    more_pages = import_batch(parser)
    log_unlicensed_summary
    enqueue_batch_transfer
    carry_on(parser, more_pages)
  end

  # Where the rest of the walk is picked up: the job queue for an
  # import a person started, the next cycle for a project's automatic
  # one.
  def carry_on(parser, more_pages)
    return record_walk_cursor(parser, more_pages) if @single_batch
    return unless more_pages && !inat_import.reload.canceled?

    enqueue_continuation(parser.last_import_id)
  end

  # 0 once the walk has covered the project's candidates, so the next
  # sweep starts at the beginning and reaches what has been identified
  # since -- an observation can be identified years after its upload.
  def record_walk_cursor(parser, more_pages)
    cursor = more_pages ? parser.last_import_id.to_i : 0
    inat_import.update_column(:walk_cursor, cursor)
    @walk_cursor = cursor
    log_step("Walk cursor at #{cursor}")
  end

  # One TransferImagesJob per batch, not per job -- so images go out
  # steadily as each batch of observations completes, rather than
  # piling up for the length of a multi-hour, multi-batch import (see
  # #4791's target design). Per-image granularity would pile up even
  # less, but isn't worth the overhead given batches take roughly a
  # minute each.
  def enqueue_batch_transfer
    image_ids = observation_importer.image_ids
    return if image_ids.empty?

    TransferImagesJob.perform_later(image_ids: image_ids)
  end

  def build_parser(id_above)
    parser = Inat::PageParser.new(inat_import, per_page: BATCH_SIZE)
    parser.last_import_id = id_above
    parser
  end

  def import_batch(parser)
    @obs_this_job = 0
    while (more_pages = parsing?(parser))
      break if @obs_this_job >= BATCH_SIZE
    end
    more_pages
  end

  def enqueue_continuation(id_above)
    @continuation_enqueued = true
    log("Batch of #{@obs_this_job} obs complete. " \
        "Enqueueing continuation from id_above #{id_above}.")
    InatImportJob.perform_later(inat_import,
                                id_above: id_above,
                                continuation: true)
  end

  def observations_requested?
    inat_import[:import_all].present? ||
      inat_id_list.present? ||
      inat_import.inat_url.present?
  end

  # `inat_ids` is nil on an import that listed none, and this runs
  # before the URL check that such an import is waiting for.
  def inat_id_list
    inat_import.inat_ids.to_s.delete(" ")
  end

  # Import the next page of iNat API results,
  # returning true if there are more pages of results, false if done.
  def parsing?(parser)
    parsed_page = parser.next_page
    return false if parsing_should_stop?(parsed_page)

    import_parsed_page_of_observations(parsed_page)
    parser.last_import_id = parsed_page["results"].last["id"]
    parser.more_pages?(parsed_page)
  end

  def parsing_should_stop?(parsed_page)
    parsed_page.nil? ||
      parsed_page["total_results"].zero? ||
      inat_import.reload.canceled? ||
      inat_import.reached_import_cap?
  end

  def import_parsed_page_of_observations(parsed_page)
    log_new_page(parsed_page)
    record_importables(parsed_page) unless @importables_set
    observation_importer.import_page(parsed_page)
    @obs_this_job += parsed_page["results"].size
    log_step("Finished importing observations on parsed page")
  end

  def record_importables(parsed_page)
    total = parsed_page["total_results"]
    @candidates_this_job = total
    updates = { importables: total }
    updates[:total_importables] = total unless
      inat_import.total_importables.to_i.positive?
    inat_import.update(updates)
    @importables_set = true
  end

  def log_new_page(parsed_page)
    log_step("Got parsed page with iNat " \
      "#{parsed_page["results"].first["id"]}-" \
      "#{parsed_page["results"].last["id"]}")
    log_step("Results on this page: #{parsed_page["results"].size}")
    log_step("Total results: #{parsed_page["total_results"]}")
  end

  def observation_importer
    @observation_importer ||=
      ::Inat::ObservationImporter.new(inat_import, user, self)
  end

  # Photos skipped for lacking an iNat license are listed on the status
  # page (InatImport#unlicensed_image_events), not reported as errors.
  def log_unlicensed_summary
    return if inat_import.import_others

    unlicensed_obs = observation_importer.unlicensed_obs_count
    return unless unlicensed_obs.positive?

    inat_import.add_response_error(
      :inat_unlicensed_obs_summary.t(count: unlicensed_obs)
    )
  end

  def non_rescuable?(error)
    error.is_a?(SignalException) ||
      error.is_a?(SystemExit) ||
      error.is_a?(NoMemoryError) ||
      error.is_a?(SystemStackError) ||
      error.is_a?(ScriptError)
  end

  def safe_done
    original_exception = $ERROR_INFO
    done
  rescue StandardError => e
    Rails.logger.error(
      "InatImportJob: done failed for import #{inat_import&.id}: #{e.message}"
    )
    # Re-raise if done failed on the happy path so the job fails visibly
    # and SolidQueue can retry. Swallow only when already handling an error,
    # so the original exception is not masked.
    raise unless original_exception
  end

  def done
    log_step("Updating inat_import state to Done")
    inat_import.update(state: "Done", ended_at: Time.zone.now)
    log(pass_summary) if automatic_pass?
    send_import_digest
  end

  # The candidate count is what this run saw, not the record's
  # `importables`: a pass reuses one record and writes that column
  # only when it imports a page, so a pass iNaturalist answers with
  # nothing would report the previous pass's figure.
  #
  # A project's automatic pass runs every ten minutes whether or not
  # iNaturalist holds anything new, so for that one the step lines give
  # way to a single `pass_summary`. An import a person started keeps
  # them: its progress is read while it runs.
  def log_step(message)
    return if automatic_pass?

    log(message)
  end

  def automatic_pass? = @single_batch

  def pass_summary
    "Automatic pass: #{@obs_this_job.to_i} of " \
      "#{@candidates_this_job.to_i} candidate(s), " \
      "#{inat_import.imported_count.to_i} imported, " \
      "#{inat_import.ignored_already_imported_count.to_i} already on MO, " \
      "walk cursor #{@walk_cursor.to_i}"
  end

  # Send one digest per notified user for the observations this run
  # added, replacing the per-naming notifications suppressed during import
  # (#4757). Best-effort: a digest failure must not fail/retry the job (that
  # would resend digests), so swallow and log.
  def send_import_digest
    Inat::ImportDigest.deliver_for(inat_import)
  rescue StandardError => e
    log("Import digest failed: #{e.class}: #{e.message}")
  end

  # The iNat login the user just authorized as -- for super importers
  # too, whose entered username is not checked against it. Runs BEFORE
  # any observations are built, so collector resolution (match_inat) can
  # link the importing user's obs during their first import.
  def record_authorized_login
    remove_exclusion
    user.update(inat_username: @authorized_login)
    log("Updated user inat_username")
  end

  # The import form's licensing consent outweighs an admin's exclusion
  # of the same iNat login, so the exclusion ends here instead of moving
  # to the user's profile (see ClaimsExcludedInatLogin).
  def remove_exclusion
    return if ExcludedInatUser.where(inat_login: @authorized_login).
              destroy_all.empty?

    log("Removed #{@authorized_login} from the excluded iNat users")
  end
end
