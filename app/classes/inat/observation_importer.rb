# frozen_string_literal: true

class Inat
  # Import a page of parsed iNat API observation search results,
  # using Inat::Obs to parse each result and
  # Inat::MoObservationBuilder to create an MO Observation.
  class ObservationImporter
    include Inat::Constants

    # Transient iNat/AWS failures worth retrying with backoff before
    # giving up on the writeback (and, ultimately, on the just-created
    # MO Observation). See #4589.
    RETRYABLE_WRITEBACK_ERRORS = [
      RestClient::ServiceUnavailable, RestClient::TooManyRequests,
      RestClient::BadGateway, RestClient::GatewayTimeout,
      RestClient::RequestTimeout, RestClient::ServerBrokeConnection
    ].freeze
    MAX_WRITEBACK_RETRIES = 3       # on a retryable writeback failure
    WRITEBACK_RETRY_BASE_SLEEP = 2  # seconds; doubles each retry (2, 4, 8)
    MAX_RETRY_AFTER_WAIT = 8        # iNat's Retry-After honored up to this

    attr_reader :inat_import, :user, :job,
                :unlicensed_obs_count, :image_ids

    include Standardization
    include Writeback

    def initialize(inat_import, user, job = nil)
      @inat_import = inat_import
      @user = user
      @job = job
      @unlicensed_obs_count = 0
      @image_ids = []
    end

    def import_page(page)
      page["results"].each do |result|
        return false if inat_import.reload.canceled?
        return false if inat_import.reached_import_cap?

        import_one_result(JSON.generate(result))
      end
    end

    # The per-obs clock starts here, so an observation's elapsed time
    # covers its import and nothing else. Started any earlier it carries
    # the page fetch too, and -- for the first observation of a
    # continuation batch -- the wait in the job queue. That is how
    # `avg_import_time` came to hold values measured in hours.
    def import_one_result(result)
      @inat_import.reset_last_obs_start
      @inat_obs = Inat::Obs.new(result)
      @observation = nil
      return if skip?

      builder = create_mo_observation
      return unless @observation

      accumulate_counts(builder)
      standardize_for_project
      finalize_import
    end

    private

    # Each check logs and counts the skip it finds, so the order matters.
    def skip?
      unimportable? || date_missing? || opted_out_other? ||
        unlicensed_other? || already_linked? || crosslinked_to_live_mo_obs?
    end

    def unimportable?
      return false if @inat_obs.taxon_importable?

      log_with_response_error("Skipped #{@inat_obs[:id]} not importable")
      inat_import.add_ignored_obs(:not_importable)
      true
    end

    def date_missing?
      return false if @inat_obs.observed_on_present?

      log_with_response_error(
        "Skipped #{@inat_obs[:id]} #{:inat_observed_missing_date.l}"
      )
      inat_import.add_ignored_obs(:date_missing, inat_id: @inat_obs[:id])
      true
    end

    # Safety net for import-others:
    # Prevent a **full** import of an
    # unlicensed observation of another iNat user. It is skipped,
    # or imported as a skeleton when the import creates skeletons.
    # Imports of the user's obss are not filtered here.
    def unlicensed_other?
      return false unless inat_import.import_others
      return false if @inat_obs[:license_code].present?
      return false if inat_import.create_skeletons

      log("Skipped #{@inat_obs[:id]} unlicensed (import-others)")
      inat_import.add_ignored_obs(:unlicensed, inat_id: @inat_obs[:id])
      true
    end

    # An observer who opted out of MO (Inat::OptOut) is imported the way an
    # unlicensed observation of another user is: skipped from an
    # import-others run unless it creates skeletons, a skeleton otherwise --
    # including from the observer themself.
    def opted_out_other?
      @opted_out = Inat::OptOut.opted_out?(@inat_obs[:user])
      return false unless @opted_out

      report_opted_out
      return false unless inat_import.import_others
      return false if inat_import.create_skeletons

      log("Skipped #{@inat_obs[:id]} observer opted out")
      true
    end

    # Once per observer per import.
    def report_opted_out
      message = :inat_user_opted_out.l(login: @inat_obs[:user].to_h[:login])
      return if inat_import.response_errors.to_s.include?(message)

      inat_import.add_response_error(message)
    end

    def skeleton?
      return true if @opted_out

      inat_import.import_others && inat_import.create_skeletons &&
        @inat_obs[:license_code].blank?
    end

    # What stops a duplicate: any typed iNat ExternalLink for this obs
    # already corresponds to an MO observation. The iNat-side
    # `without_field` filter only trims how much iNat sends back, and
    # is skipped for explicit id lists and recheck_all runs. The
    # import ExternalLink's unique index is the backstop if two
    # imports race each other.
    def already_linked?
      return false unless blocking_links.exists?

      log("Skipped #{@inat_obs[:id]} already linked to an MO observation")
      inat_import.add_ignored_obs(:already_imported)
      true
    end

    # The iNat obs carries an MO URL (field 5005) with no MO-side link — a
    # cross-reference hand-set on iNat. When the MO obs is alive,
    # materialize the missing remote_manual link (#4565) and skip the
    # import. A blank, dead (MO obs deleted), or unparseable value blocks
    # nothing: the obs is importable again.
    def crosslinked_to_live_mo_obs?
      mo_obs = live_crosslinked_mo_obs
      return false if !mo_obs || citing_crosslinked_obs

      link = create_crosslink(mo_obs)
      outcome = link ? "recorded the link" : "failed to record the link"
      log("Skipped #{@inat_obs[:id]} cross-referenced on iNat " \
          "to MO #{mo_obs.id}; #{outcome}")
      inat_import.add_ignored_obs(:already_imported)
      true
    end

    # A cross-reference to an MO Observation that also cites this iNat
    # record is no duplicate: the two point at each other because the
    # iNat record is a copy of that Observation's collection (a foray
    # slip citing the collector's iNat number), which is imported into
    # its Occurrence like any cited record.
    def blocking_links
      links = ExternalLink.where(target_type: "Observation",
                                 external_site_id: inat_site.id,
                                 external_id: @inat_obs[:id].to_s)
      citing = citing_crosslinked_obs
      return links unless citing

      links.where.not(id: links.remote_manual.where(target_id: citing.id))
    end

    def citing_crosslinked_obs
      return @citing_crosslinked_obs if defined?(@citing_crosslinked_obs)

      mo_obs = live_crosslinked_mo_obs
      @citing_crosslinked_obs = (mo_obs if mo_obs && cites_this?(mo_obs))
    end

    def cites_this?(mo_obs)
      Inat::CitationLinker.cited_ids(mo_obs.notes).
        include?(@inat_obs[:id].to_s)
    end

    def live_crosslinked_mo_obs
      return @live_crosslinked_mo_obs if defined?(@live_crosslinked_mo_obs)

      @live_crosslinked_mo_obs = find_crosslinked_mo_obs
    end

    def find_crosslinked_mo_obs
      value = @inat_obs.mo_url_field_value
      return nil if value.blank?

      mo_obs_id = value[MO_URL_FIELD_VALUE_ID_RE, 1]
      return nil unless mo_obs_id

      Observation.find_by(id: mo_obs_id)
    end

    # Returns the created link, or nil when validation failed.
    def create_crosslink(mo_obs)
      ExternalLink.create!(
        user: @user, target: mo_obs, external_site: inat_site,
        external_id: @inat_obs[:id].to_s, relationship: :remote_manual
      )
    rescue ActiveRecord::RecordInvalid => e
      Rails.logger.warn(
        "InatImport: failed to create remote_manual ExternalLink for " \
        "Observation #{mo_obs.id} (iNat #{@inat_obs[:id]}): #{e.message}"
      )
      nil
    end

    # Cached iNaturalist ExternalSite for this importer instance — avoids
    # one find_by per imported observation across already_imported? and
    # the builder's import ExternalLink (#4299).
    def inat_site
      @inat_site ||= ExternalSite.inaturalist
    end

    def log_with_response_error(msg)
      log(msg)
      @inat_import.add_response_error(msg)
    end

    def create_mo_observation
      builder = Inat::MoObservationBuilder.new(
        inat_obs: @inat_obs, user: @user, skeleton: skeleton?,
        external_site: inat_site,
        inat_import: @inat_import
      )
      @observation = builder.mo_observation
      builder
    rescue ActiveRecord::RecordNotUnique
      # The import ExternalLink's unique index caught a race between
      # simultaneous jobs after `already_imported?` returned false.
      # Treat the same as the pre-check skip.
      @observation = nil
      log("Skipped #{@inat_obs[:id]} already imported (race)")
      nil
    rescue StandardError => e
      @observation = nil
      log_with_response_error(
        "Failed to import iNat #{@inat_obs[:id]}: #{e.message}"
      )
      nil
    end

    def accumulate_counts(builder)
      @unlicensed_obs_count += builder.unlicensed_obs
      @image_ids.concat(builder.created_image_ids)
      record_unlicensed_images(builder)
      return unless builder.unlicensed_obs == 1
      return if skeleton?

      inat_import.add_license_added_obs(inat_id: @inat_obs[:id])
    end

    def finalize_import
      update_inat_observation if @inat_import.writes_back?
      log("Imported iNat #{@inat_obs[:id]} as MO #{@observation.id}" \
          "#{" (skeleton)" if skeleton?}")
      increment_imported_counts
      update_timings
    rescue StandardError => e
      log_with_response_error(
        "Failed to finalize import of iNat #{@inat_obs[:id]}: #{e.message}"
      )
      @observation&.destroy
      nil
    end

    def increment_imported_counts
      @inat_import.increment!(:imported_count)
      @inat_import.increment!(:total_imported_count)
      @inat_import.increment!(:skeleton_imported_count) if skeleton?
    end

    # Cumulative moving average of what an observation costs this run,
    # which `InatImport#estimated_remaining_time` prices the rest of the
    # run with. The count is this run's, so the first observation sets
    # the average outright and later ones pull it toward the mean.
    # https://en.wikipedia.org/wiki/Moving_average#Cumulative_moving_average
    def update_timings
      elapsed = @inat_import.last_obs_elapsed_time
      count = @inat_import.imported_count.to_i
      current_avg = @inat_import.avg_import_time.to_f
      new_avg = current_avg + (elapsed - current_avg) / count
      @inat_import.update(
        total_seconds: @inat_import.total_seconds.to_i + elapsed,
        avg_import_time: new_avg
      )
    end

    def log(message)
      return unless job

      job.log(message)
    end
  end
end
