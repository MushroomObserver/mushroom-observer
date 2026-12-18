# frozen_string_literal: true

require "test_helper"

class InatImportTest < ActiveSupport::TestCase
  def test_inat_username_normalized_to_lowercase
    import = inat_imports(:rolf_inat_import)
    import.update(inat_username: " MixedCase ")

    assert_equal("mixedcase", import.inat_username,
                 "inat_username should be stripped and downcased " \
                 "(iNat logins are lowercase)")
  end

  def test_total_expected_time_tabula_rasa
    zero_out_prior_import_records
    import = inat_imports(:rolf_inat_import)

    assert_equal(
      import.total_importables * InatImport::BASE_AVG_IMPORT_SECONDS,
      import.total_expected_time,
      "If nobody has imported anhy iNat obss, " \
      "total expected time for the 1st import should be the system default"
    )
  end

  def zero_out_prior_import_records
    prior_imports = InatImport.where.not(total_imported_count: nil)
    prior_imports.each do |import|
      import.update(total_imported_count: nil, total_seconds: nil)
    end
  end

  def test_total_expected_time_user_without_prior_imports
    import = inat_imports(:rolf_inat_import)

    assert_equal(
      import.total_importables *
        InatImport.sum(:total_seconds) / InatImport.sum(:total_imported_count),
      import.total_expected_time
    )
  end

  def test_total_expected_time_user_with_prior_imports
    import = inat_imports(:roy_inat_import)

    assert_equal(import.total_importables * import.initial_avg_import_seconds,
                 import.total_expected_time)
  end

  # A user's import history is summed across ALL their import records, not
  # read off a single one, so it survives the move to one record per import.
  def test_personal_avg_sums_across_a_users_imports
    user = users(:rolf)
    InatImport.where(user: user).
      update_all(total_imported_count: nil, total_seconds: nil)
    InatImport.create!(user: user, total_imported_count: 2, total_seconds: 20)
    InatImport.create!(user: user, total_imported_count: 3, total_seconds: 40)

    import = InatImport.new(user: user)

    # (20 + 40) seconds / (2 + 3) observations = 12 seconds per observation
    assert_equal(12, import.initial_avg_import_seconds)
  end

  def test_estimated_remaining_time_extrapolates_from_progress
    import = inat_imports(:rolf_inat_import)
    import.update!(state: "Importing", total_importables: 20,
                   imported_count: 5, avg_import_time: 2,
                   started_at: 10.seconds.ago, ended_at: nil)

    # 15 left at the 2 s/obs this run is importing at.
    assert_equal(30, import.estimated_remaining_time,
                 "ETA should extrapolate from the observed import rate")
  end

  # A re-run skips what it already holds. Those are observations the run
  # is done with, so they shrink the queue; before, imported_count stayed
  # at 0 through the whole page and the estimate held its opening guess.
  def test_estimated_remaining_time_counts_skipped_observations
    import = inat_imports(:rolf_inat_import)
    import.update!(state: "Importing", total_importables: 20,
                   imported_count: 0, ignored_already_imported_count: 10,
                   avg_import_time: 2, started_at: 10.seconds.ago,
                   ended_at: nil)

    assert_equal(20, import.estimated_remaining_time,
                 "Skipped observations should shrink the queue")
    assert_operator(import.estimated_remaining_time, :<,
                    import.total_expected_time,
                    "A run that has skipped half its page should not still " \
                    "report its opening estimate")
  end

  # Skips are an ExternalLink lookup; imports are a round trip with
  # photos. Pricing the observations still to come at the blended rate
  # of a page that was mostly skips says a minute of work takes seconds.
  def test_estimated_remaining_time_prices_the_rest_at_the_import_rate
    import = inat_imports(:rolf_inat_import)
    import.update!(state: "Importing", total_importables: 20,
                   imported_count: 1, ignored_already_imported_count: 10,
                   avg_import_time: 5, started_at: 10.seconds.ago,
                   ended_at: nil)

    # 9 left at 5 s/import. Dividing elapsed by everything processed
    # would price them at under a second each.
    assert_equal(45, import.estimated_remaining_time,
                 "Only imports should set the pace for what is left")
  end

  # Both kinds shrink the queue even though only one sets the rate.
  def test_estimated_remaining_time_mixes_imported_and_skipped
    import = inat_imports(:rolf_inat_import)
    import.update!(state: "Importing", total_importables: 20,
                   imported_count: 2, ignored_already_imported_count: 6,
                   ignored_unlicensed_count: 2, avg_import_time: 3,
                   started_at: 10.seconds.ago, ended_at: nil)

    assert_equal(30, import.estimated_remaining_time,
                 "10 of 20 processed leaves 10 at the import rate")
  end

  # Before the first import there is no measured rate to use.
  def test_estimated_remaining_time_falls_back_to_the_up_front_rate
    import = inat_imports(:rolf_inat_import)
    import.update!(state: "Importing", total_importables: 20,
                   imported_count: 0, ignored_already_imported_count: 10,
                   avg_import_time: nil, started_at: 10.seconds.ago,
                   ended_at: nil)

    assert_equal(10 * import.initial_avg_import_seconds,
                 import.estimated_remaining_time,
                 "With nothing imported yet, use the up-front average")
  end

  # More observations skipped than the estimate expected leaves nothing to
  # do, not a negative amount of time.
  def test_estimated_remaining_time_does_not_go_negative
    import = inat_imports(:rolf_inat_import)
    import.update!(state: "Importing", total_importables: 5,
                   imported_count: 2, ignored_already_imported_count: 8,
                   started_at: 10.seconds.ago, ended_at: nil)

    assert_equal(0, import.estimated_remaining_time,
                 "Processing past the estimated total should report 0 left")
  end

  def test_estimated_remaining_time_before_any_imported
    import = inat_imports(:rolf_inat_import)
    import.update!(state: "Importing", total_importables: 10,
                   imported_count: 0, ignored_already_imported_count: 0,
                   started_at: Time.zone.now, ended_at: nil)

    assert_equal(import.total_expected_time, import.estimated_remaining_time,
                 "Before any obs imported, fall back to the up-front estimate")
  end

  def test_estimated_remaining_time_zero_when_done
    assert_equal(0, inat_imports(:lone_wolf_import).estimated_remaining_time)
  end

  def test_total_expected_time_capped_when_over_cap
    import = inat_imports(:roy_inat_import)
    import.update!(total_importables: InatImport::MAX_IMPORTABLE + 50)

    assert_equal(
      InatImport::MAX_IMPORTABLE * import.initial_avg_import_seconds,
      import.total_expected_time,
      "Expected time should reflect the capped target, not the raw " \
      "(uncapped) total_importables"
    )
  end

  def test_estimated_remaining_time_before_any_imported_capped_when_over_cap
    import = inat_imports(:rolf_inat_import)
    import.update!(state: "Importing",
                   total_importables: InatImport::MAX_IMPORTABLE + 50,
                   imported_count: 0, started_at: Time.zone.now,
                   ended_at: nil)

    assert_equal(
      import.total_expected_time, import.estimated_remaining_time,
      "Before any obs imported, fall back to the up-front (capped) estimate"
    )
  end

  def test_extrapolated_remaining_time_uses_capped_total
    import = inat_imports(:rolf_inat_import)
    import.update!(total_importables: InatImport::MAX_IMPORTABLE + 50,
                   imported_count: 5, avg_import_time: 2,
                   ignored_not_importable_count: 0,
                   ignored_date_missing_count: 0,
                   ignored_already_imported_count: 0,
                   ignored_unlicensed_count: 0)

    remaining = InatImport::MAX_IMPORTABLE - 5

    assert_equal(
      remaining * 2, import.send(:extrapolated_remaining_time),
      "Extrapolation should use the capped total, not the raw " \
      "(uncapped) total_importables"
    )
  end

  def test_adequate_constraints
    assert(
      inat_imports(:rolf_inat_import).adequate_constraints?,
      "iNat username adequately constrains imports"
    )

    assert_not(
      inat_imports(:ollie_inat_import).adequate_constraints?,
      "Import without an iNat username does not adequately constrain imports"
    )

    # Not-own superimporter: needs username OR specific IDs
    superimporter_import = inat_imports(:dick_inat_import)

    not_own_with_username_import = superimporter_import.dup.tap do |i|
      i.import_others = true
      i.inat_username = "some_user"
      i.inat_ids = ""
    end
    assert(not_own_with_username_import.adequate_constraints?,
           "Not-own import with username should be adequately constrained")

    not_own_with_ids_import = superimporter_import.dup.tap do |i|
      i.import_others = true
      i.inat_username = ""
      i.inat_ids = "123,456"
    end
    assert(not_own_with_ids_import.adequate_constraints?,
           "Not-own import with specific IDs should be adequately constrained")

    not_own_no_constraints_import = superimporter_import.dup.tap do |i|
      i.import_others = true
      i.inat_username = ""
      i.inat_ids = ""
    end
    assert_not(not_own_no_constraints_import.adequate_constraints?,
               "Not-own import with no username or IDs should " \
               "not be adequately constrained")
  end

  def test_super_importer
    assert(
      InatImport.super_importer?(users(:dick)),
      "Dick is a super importer"
    )
    assert_not(
      InatImport.super_importer?(users(:roy)),
      "Roy is not a super importer"
    )
  end

  def test_add_response_error_with_exception
    import = inat_imports(:rolf_inat_import)
    error = StandardError.new("Exception error message")

    import.add_response_error(error)
    import.reload

    assert_match(/Exception error message/, import.response_errors)
  end

  def test_add_response_error_with_rest_client_response
    import = inat_imports(:rolf_inat_import)
    net_res = Net::HTTPBadRequest.new("1.1", 400, "Bad Request")
    req = RestClient::Request.new(method: :get, url: "http://example.com")
    response = RestClient::Response.create("iNat API error", net_res, req)

    import.add_response_error(response)
    import.reload

    assert_match(/iNat API error/, import.response_errors,
                 "RestClient::Response body should be added to response_errors")
  end

  def test_response_errors_initialized_on_new_instance
    import = InatImport.new(user: users(:rolf))

    assert_not_nil(import.response_errors,
                   "response_errors should be initialized to empty string")
    assert_equal("", import.response_errors,
                 "response_errors should be initialized to empty string")
  end

  def test_stuck_when_importing_and_stale
    import = inat_imports(:katrina_inat_import)
    import.update_column(:updated_at,
                         InatImport::STUCK_THRESHOLD.ago - 1.second)

    assert(import.stuck?,
           "Import in Importing state with stale updated_at should be stuck")
  end

  def test_not_stuck_when_importing_but_recent
    import = inat_imports(:katrina_inat_import)
    import.update_column(:updated_at, Time.zone.now)

    assert_not(import.stuck?,
               "Import with recent updated_at should not be stuck")
  end

  def test_not_stuck_when_done
    import = inat_imports(:lone_wolf_import)

    assert_not(import.stuck?, "Done import should not be stuck")
  end

  def test_abandoned_scope
    stale = inat_imports(:rolf_inat_import)
    stale.update!(state: "Authorizing")
    stale.update_column(:updated_at,
                        InatImport::ABANDONED_THRESHOLD.ago - 1.second)
    recent = inat_imports(:mary_inat_import)
    recent.update!(state: "Authenticating")

    abandoned = InatImport.abandoned
    assert_includes(abandoned, stale,
                    "Stale Authorizing import should be abandoned")
    assert_not_includes(abandoned, recent,
                        "Recent Authenticating import should not be abandoned")
    assert_not_includes(abandoned, inat_imports(:katrina_inat_import),
                        "Importing import is stuck, not abandoned")
  end

  def test_ignored_total_count
    import = inat_imports(:rolf_inat_import)
    import.update!(
      ignored_not_importable_count: 3,
      ignored_date_missing_count: 2,
      ignored_already_imported_count: 1
    )

    assert_equal(6, import.ignored_total_count)
  end

  def test_ignored_total_count_with_nils
    import = inat_imports(:rolf_inat_import)

    assert_equal(0, import.ignored_total_count,
                 "nil counts should sum as 0")
  end

  def test_add_response_error_without_prior_errors
    import = InatImport.new(user: users(:rolf))
    import.save!

    import.add_response_error("Test error message")

    assert_match(/Test error message/, import.response_errors,
                 "Error message should be added to response_errors")
  end

  def test_new_instance_initializes_id_arrays
    import = InatImport.new(user: users(:rolf))

    assert_equal([], import.date_missing_inat_ids)
    assert_equal([], import.license_added_inat_ids)
  end

  def test_add_ignored_obs_date_missing_increments_count_and_appends_id
    import = inat_imports(:rolf_inat_import)

    import.add_ignored_obs(:date_missing, inat_id: 42)
    import.reload

    assert_equal(1, import.ignored_date_missing_count)
    assert_equal([42], import.date_missing_inat_ids)
  end

  def test_add_ignored_obs_unlicensed_increments_count_and_appends_id
    import = inat_imports(:rolf_inat_import)
    inat_ids = [10, 20]

    inat_ids.each { |inat_id| import.add_ignored_obs(:unlicensed, inat_id:) }
    import.reload

    assert_equal(inat_ids.size, import.ignored_unlicensed_count,
                 "Should count each ignored unlicensed obs")
    assert_equal(inat_ids, import.unlicensed_inat_ids,
                 "Should record each ignored unlicensed obs's id")
  end

  def test_add_ignored_obs_date_missing_nil_id_still_increments
    import = inat_imports(:rolf_inat_import)

    import.add_ignored_obs(:date_missing, inat_id: nil)
    import.reload

    assert_equal(1, import.ignored_date_missing_count)
    assert_equal([], import.date_missing_inat_ids)
  end

  def test_add_ignored_obs_date_missing_accumulates_multiple_ids
    import = inat_imports(:rolf_inat_import)

    import.add_ignored_obs(:date_missing, inat_id: 10)
    import.add_ignored_obs(:date_missing, inat_id: 20)
    import.reload

    assert_equal(2, import.ignored_date_missing_count)
    assert_equal([10, 20], import.date_missing_inat_ids)
  end

  def test_add_ignored_obs_unknown_reason_raises
    import = inat_imports(:rolf_inat_import)

    assert_raises(ArgumentError) do
      import.add_ignored_obs(:bogus_reason)
    end
  end

  def test_add_license_added_obs_appends_id
    import = inat_imports(:rolf_inat_import)

    import.add_license_added_obs(inat_id: 99)
    import.reload

    assert_equal([99], import.license_added_inat_ids)
  end

  def test_add_license_added_obs_accumulates_multiple_ids
    import = inat_imports(:rolf_inat_import)

    import.add_license_added_obs(inat_id: 11)
    import.add_license_added_obs(inat_id: 22)
    import.reload

    assert_equal([11, 22], import.license_added_inat_ids)
  end

  def test_reached_import_cap_false_below_cap
    import = inat_imports(:rolf_inat_import)
    import.update_columns(imported_count: InatImport::MAX_IMPORTABLE - 1)

    assert_not(import.reached_import_cap?)
  end

  def test_reached_import_cap_true_at_cap
    import = inat_imports(:rolf_inat_import)
    import.update_columns(imported_count: InatImport::MAX_IMPORTABLE)

    assert(import.reached_import_cap?)
  end

  def test_reached_import_cap_true_above_cap
    import = inat_imports(:rolf_inat_import)
    import.update_columns(imported_count: InatImport::MAX_IMPORTABLE + 1)

    assert(import.reached_import_cap?)
  end

  # A flat ceiling rather than a number a project sets for itself
  # (#5853), read against what the project has taken in all-time.
  def test_reached_import_cap_reads_the_flat_ceiling
    cap = Inat::Constants::IMPORT_CAP
    import = inat_imports(:rolf_inat_import)
    import.update_columns(project_id: projects(:eol_project).id,
                          imported_count: 0, total_imported_count: cap - 1)

    assert_not(import.reached_import_cap?)

    import.update_columns(total_imported_count: cap)

    assert(import.reached_import_cap?)
  end

  # Someone importing their iNaturalist observations is not a project
  # taking in other people's, so the ceiling does not apply.
  def test_an_import_with_no_project_is_not_capped
    import = inat_imports(:rolf_inat_import)
    import.update_columns(project_id: nil, imported_count: 0,
                          total_imported_count: Inat::Constants::IMPORT_CAP)

    assert_not(import.reached_import_cap?)
  end

  def test_reached_import_cap_false_when_nil
    import = inat_imports(:rolf_inat_import)
    import.update_columns(imported_count: nil)

    assert_not(import.reached_import_cap?)
  end

  def test_excess_over_cap_zero_below_cap
    assert_equal(
      0, InatImport.excess_over_cap(InatImport::MAX_IMPORTABLE - 1),
      "Count below MAX_IMPORTABLE should have no excess"
    )
  end

  def test_excess_over_cap_zero_at_cap
    assert_equal(
      0, InatImport.excess_over_cap(InatImport::MAX_IMPORTABLE),
      "Count exactly at MAX_IMPORTABLE should have no excess"
    )
  end

  def test_excess_over_cap_positive_above_cap
    assert_equal(
      1, InatImport.excess_over_cap(InatImport::MAX_IMPORTABLE + 1),
      "Count 1 above MAX_IMPORTABLE should have excess of 1"
    )
  end

  def test_excess_over_cap_zero_when_nil
    assert_equal(
      0, InatImport.excess_over_cap(nil),
      "Nil count should have no excess"
    )
  end

  def test_capped_total_importables_below_cap
    import = inat_imports(:rolf_inat_import)
    import.update_columns(total_importables: InatImport::MAX_IMPORTABLE - 1)

    assert_equal(
      InatImport::MAX_IMPORTABLE - 1, import.capped_total_importables,
      "Total below MAX_IMPORTABLE should be unchanged"
    )
  end

  def test_capped_total_importables_above_cap
    import = inat_imports(:rolf_inat_import)
    import.update_columns(total_importables: InatImport::MAX_IMPORTABLE + 50)

    assert_equal(
      InatImport::MAX_IMPORTABLE, import.capped_total_importables,
      "Total above MAX_IMPORTABLE should be capped"
    )
  end

  def test_capped_total_importables_zero_when_nil
    import = inat_imports(:rolf_inat_import)
    import.update_columns(total_importables: nil)

    assert_equal(
      0, import.capped_total_importables,
      "Nil total_importables should cap to zero"
    )
  end

  def test_reimport_url_returns_stored_original_ui_url
    import = inat_imports(:rolf_inat_import)
    original_url = "https://www.inaturalist.org/observations?taxon_id=48701"
    import.update_columns(original_inat_url: original_url)

    assert_equal(
      original_url, import.reimport_url,
      "reimport_url should return the stored original URL verbatim"
    )
  end

  def test_reimport_url_returns_stored_original_api_url
    import = inat_imports(:rolf_inat_import)
    original_url =
      "https://api.inaturalist.org/v1/observations?taxon_id=48701&d1=2020-01-01"
    import.update_columns(original_inat_url: original_url)

    assert_equal(
      original_url, import.reimport_url,
      "reimport_url should preserve the API host, not rewrite it to the " \
      "UI host -- UI and API search params do not fully overlap"
    )
  end

  def test_reimport_url_falls_back_to_inat_url_when_original_blank
    import = inat_imports(:rolf_inat_import)
    stored_query = "taxon_id=48701&user_login=rolf"
    import.update_columns(original_inat_url: nil, inat_url: stored_query)

    assert_equal(
      "#{Inat::Constants::SITE}/observations?#{stored_query}",
      import.reimport_url,
      "reimport_url should rebuild a UI URL from inat_url for a record " \
      "predating original_inat_url, so its reimport link still lands " \
      "in URL mode instead of defaulting to \"import all\""
    )
  end

  def test_reimport_url_nil_when_both_url_columns_blank
    import = inat_imports(:rolf_inat_import)
    import.update_columns(original_inat_url: nil, inat_url: nil)

    assert_nil(
      import.reimport_url,
      "reimport_url should be nil when neither URL column was stored"
    )
  end

  # #5259 review recorders: both JSON columns default to [] and append.
  def test_constraint_violation_and_unlicensed_image_recording
    import = inat_imports(:rolf_inat_import)

    assert_equal([], import.constraint_violation_obs_ids)
    import.add_constraint_violation_obs(123)
    import.add_constraint_violation_obs(456)
    import.add_constraint_violation_obs(123)
    assert_equal([123, 456], import.reload.constraint_violation_obs_ids,
                 "A re-recorded observation must not duplicate")

    assert_equal([], import.unlicensed_image_events)
    import.add_unlicensed_image_event(inat_id: 987, login: "somebody",
                                      license_code: nil, count: 2)
    event = import.reload.unlicensed_image_events.first
    assert_equal(987, event["inat_id"])
    assert_equal("somebody", event["login"])
    assert_nil(event["license_code"])
    assert_equal(2, event["count"])
  end

  # The environment decides for an import that was not told either way,
  # and it decides for an unattended pass through the same predicate.
  def test_whether_an_import_writes_its_link_back
    import = inat_imports(:rolf_inat_import)

    assert_predicate(import, :writeback_default?)
    assert_equal(InatImport.writes_back_by_default?, import.writes_back?)

    import.writeback_skip!

    assert_not(import.writes_back?)

    import.writeback_force!

    assert(import.writes_back?)
  end

  # What the ten-minute cycle brings in has had nobody watching, so
  # the record it runs through is told apart from an import a
  # person started (#5853).
  def test_the_cycle_record_is_the_automatic_one
    by_hand = inat_imports(:rolf_inat_import)

    assert_not(by_hand.automatic?)

    cycle = InatImport.create!(user: users(:rolf),
                               project_id: projects(:eol_project).id,
                               import_others: true)

    assert(cycle.automatic?)
    assert_equal([cycle],
                 InatImport.automatic_for(projects(:eol_project).id).to_a)
  end

  def test_the_default_follows_the_environment
    assert(InatImport.writes_back_by_default?,
           "the test environment stands in for production here")

    Rails.env.stub(:development?, true) do
      assert_not(InatImport.writes_back_by_default?)
    end
  end
end
