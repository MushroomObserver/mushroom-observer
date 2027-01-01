# frozen_string_literal: true

require("test_helper")

class InatProjectSlipStandardizerTest < UnitTestCase
  def setup
    @project = projects(:open_membership_project) # prefix OPEN
    @import = inat_imports(:rolf_inat_import)
    @import.update!(project: @project)
    @user = @import.user
  end

  def standardizer
    Inat::ProjectSlipStandardizer.new(@import)
  end

  def import_obs(fixture)
    obs = observations(fixture)
    obs.update_column(:occurrence_id, nil)
    obs.update!(inat_import: @import, reflected_at: Time.zone.now)
    obs
  end

  def native_with_slip(fixture, code:, citing:)
    obs = observations(fixture)
    obs.update_column(:occurrence_id, nil)
    obs.update!(field_slip: FieldSlip.find_or_create_by_code(code, @user))
    obs.update!(notes: { Other: "iNat #{citing}" })
    obs
  end

  def test_inactive_without_a_project
    @import.update!(project: nil)
    obs = import_obs(:minimal_unknown_obs)

    standardizer.standardize(obs, inat_id: "111222333")

    assert_not(standardizer.active?)
    assert_not_includes(@project.observations.reload, obs)
  end

  def test_bare_observation_joins_the_project
    obs = import_obs(:minimal_unknown_obs)
    assert_not(@project.member?(@user), "premise: importer not a member")

    standardizer.standardize(obs, inat_id: "111222333")

    assert_includes(@project.observations.reload, obs)
    assert(@project.member?(@user),
           "Filing into the project enrolls the importer (#4932)")
  end

  def test_joins_native_partner_occurrence
    inat_id = "987654321"
    native = native_with_slip(:coprinus_comatus_obs, code: "OPEN-9001",
                                                     citing: inat_id)
    obs = import_obs(:detailed_unknown_obs)
    native.update_column(:log_updated_at, 1.year.ago)

    standardizer.standardize(obs, inat_id: inat_id)

    obs.reload
    assert_equal(native.reload.occurrence_id, obs.occurrence_id,
                 "Import observation should join the native's occurrence")
    assert_equal(native.id, obs.occurrence.primary_observation_id,
                 "The native member stays the occurrence's primary")
    assert_includes(@project.observations.reload, obs)
    assert_operator(native.log_updated_at, :>, 1.minute.ago,
                    "The primary moves up in Activity order (#5840)")
  end

  def native_with_voucher(fixture, code:, voucher:)
    obs = observations(fixture)
    obs.update_column(:occurrence_id, nil)
    obs.update!(field_slip: FieldSlip.find_or_create_by_code(code, @user))
    obs.update!(notes: { MycoMap_Voucher_Number: voucher })
    obs
  end

  def test_voucher_numbers
    fields = [{ field_id: Inat::Constants::VOUCHER_NUMBERS_FIELD_ID,
                name: "Voucher Number(s)", value: "n26-0005, N26-0006" },
              { field_id: 1162, name: "Voucher Specimen Taken",
                value: "Yes" }]

    assert_equal(%w[N26-0005 N26-0006],
                 Inat::ProjectSlipStandardizer.voucher_numbers(fields))
    assert_empty(Inat::ProjectSlipStandardizer.voucher_numbers([]))
    assert_empty(Inat::ProjectSlipStandardizer.voucher_numbers(nil))
  end

  def test_joins_native_by_mycomap_voucher
    native = native_with_voucher(:coprinus_comatus_obs, code: "OPEN-9011",
                                                        voucher: "N26-0005")
    obs = import_obs(:detailed_unknown_obs)

    standardizer.standardize(obs, inat_id: "391437873",
                                  vouchers: %w[N26-0005])

    assert_equal(native.reload.occurrence_id, obs.reload.occurrence_id,
                 "A matching MycoMap voucher joins the native's occurrence")
    assert_equal("OPEN-9011", obs.occurrence.field_slip.code)
  end

  def test_voucher_match_is_exact
    native_with_voucher(:coprinus_comatus_obs, code: "OPEN-9012",
                                               voucher: "N26-00050")
    obs = import_obs(:detailed_unknown_obs)

    standardizer.standardize(obs, inat_id: "391437874",
                                  vouchers: %w[N26-0005])

    assert_nil(obs.reload.occurrence_id,
               "A number containing the voucher is not a match")
  end

  def test_voucher_naming_two_occurrences_is_not_linked
    native_with_voucher(:coprinus_comatus_obs, code: "OPEN-9013",
                                               voucher: "N26-0497")
    native_with_voucher(:agaricus_campestris_obs, code: "OPEN-9014",
                                                  voucher: "N26-0497")
    obs = import_obs(:detailed_unknown_obs)

    standardizer.standardize(obs, inat_id: "391437875",
                                  vouchers: %w[N26-0497])

    assert_nil(obs.reload.occurrence_id,
               "An ambiguous voucher is left for review")
    assert_includes(@project.observations.reload, obs)
  end

  def test_voucher_on_another_projects_slip_is_not_linked
    native_with_voucher(:coprinus_comatus_obs, code: "EOL-9015",
                                               voucher: "N26-0006")
    obs = import_obs(:detailed_unknown_obs)

    standardizer.standardize(obs, inat_id: "391437876",
                                  vouchers: %w[N26-0006])

    assert_nil(obs.reload.occurrence_id)
  end

  # #5317: the native, created in the id room with a rough default,
  # adopts its reflection's non-obscured iNat location on import.
  def test_adopts_reflection_location_onto_native
    inat_id = "987654322"
    native = native_with_slip(:coprinus_comatus_obs, code: "OPEN-9010",
                                                     citing: inat_id)
    native.update!(lat: 39.25, lng: -123.75, location: locations(:albion))
    obs = import_obs(:detailed_unknown_obs)
    obs.update!(lat: 38.538, lng: -123.318, alt: 30,
                location: locations(:gualala), gps_hidden: false)

    standardizer.standardize(obs, inat_id: inat_id)

    native.reload
    assert_equal(locations(:gualala).id, native.location_id,
                 "native should adopt the reflection's location")
    assert_in_delta(38.538, native.lat, 0.0001)
    assert_in_delta(-123.318, native.lng, 0.0001)
  end

  # An obscured reflection carries blurred coords; do not overwrite the
  # native with them.
  def test_does_not_adopt_obscured_reflection_location
    inat_id = "987654323"
    native = native_with_slip(:coprinus_comatus_obs, code: "OPEN-9011",
                                                     citing: inat_id)
    native.update!(lat: 39.25, lng: -123.75, location: locations(:albion))
    obs = import_obs(:detailed_unknown_obs)
    obs.update!(lat: 38.538, lng: -123.318,
                location: locations(:gualala), gps_hidden: true)

    standardizer.standardize(obs, inat_id: inat_id)

    assert_equal(locations(:albion).id, native.reload.location_id,
                 "an obscured reflection must not overwrite the location")
  end

  # When the native already carries the reflection's location and
  # coordinates, same_location? short-circuits and adoption is skipped
  # (exercises the coordinate comparison, not just the location_id one).
  def test_skips_adoption_when_location_already_matches
    inat_id = "987654324"
    native = native_with_slip(:coprinus_comatus_obs, code: "OPEN-9012",
                                                     citing: inat_id)
    native.update!(lat: 38.538, lng: -123.318, location: locations(:gualala))
    obs = import_obs(:detailed_unknown_obs)
    obs.update!(lat: 38.538, lng: -123.318,
                location: locations(:gualala), gps_hidden: false)

    standardizer.standardize(obs, inat_id: inat_id)

    native.reload
    assert_equal(locations(:gualala).id, native.location_id)
    assert_in_delta(38.538, native.lat, 0.0001)
    assert_in_delta(-123.318, native.lng, 0.0001)
  end

  def test_merges_reused_slip_occurrence_into_native
    inat_id = "987650001"
    native = native_with_slip(:coprinus_comatus_obs, code: "OPEN-9005",
                                                     citing: inat_id)
    obs = import_obs(:detailed_unknown_obs)
    obs.update!(field_slip: FieldSlip.find_or_create_by_code("EOL-9005",
                                                             @user))

    standardizer.standardize(obs, inat_id: inat_id)

    obs.reload
    assert_equal(native.reload.occurrence_id, obs.occurrence_id,
                 "The reused slip's occurrence should merge into the " \
                 "native's; its correct slip wins")
    assert_equal("OPEN-9005", obs.occurrence.field_slip.code)
  end

  def test_reassigns_wrong_project_slip
    obs = import_obs(:minimal_unknown_obs)
    slip = FieldSlip.find_or_create_by_code("EOL-9002", @user)
    obs.update!(field_slip: slip)

    standardizer.standardize(obs, inat_id: "111222444")

    assert_equal(@project.id, slip.reload.project_id,
                 "A slip from another prefix moves to the target project")
    assert_includes(@project.observations.reload, obs)
  end

  def test_attaches_target_prefix_code_from_notes
    obs = import_obs(:minimal_unknown_obs)
    obs.update!(notes: { Other: "wrote code OPEN-9003 on the slip" })

    standardizer.standardize(obs, inat_id: "111222555")

    assert_equal("OPEN-9003", obs.reload.occurrence&.field_slip&.code,
                 "The code written in the notes should attach its slip")
    assert_includes(@project.observations.reload, obs)
  end

  def test_notes_code_join_keeps_native_primary
    native = observations(:coprinus_comatus_obs)
    native.update_column(:occurrence_id, nil)
    native.update!(field_slip: FieldSlip.find_or_create_by_code("OPEN-9004",
                                                                @user))
    obs = import_obs(:detailed_unknown_obs)
    obs.update!(notes: { Other: "slip OPEN-9004" })

    standardizer.standardize(obs, inat_id: "111222666")

    occurrence = obs.reload.occurrence
    assert_equal(native.reload.occurrence_id, occurrence.id)
    assert_equal(native.id, occurrence.primary_observation_id,
                 "A reflection joining an in-use slip must not stay primary")
  end

  def test_non_admin_constraint_violation_is_recorded_not_added
    @project.update!(start_date: Date.new(2020, 1, 1),
                     end_date: Date.new(2020, 1, 2))
    assert_not(@project.is_admin?(@user), "premise: importer is not admin")
    obs = import_obs(:minimal_unknown_obs)
    obs.update!(when: Date.new(2024, 6, 1))

    standardizer.standardize(obs, inat_id: "111222777")

    assert_not_includes(@project.observations.reload, obs)
    assert_includes(@import.reload.constraint_violation_obs_ids, obs.id)
  end

  def test_admin_import_adds_despite_constraints
    @project.update!(start_date: Date.new(2020, 1, 1),
                     end_date: Date.new(2020, 1, 2))
    admin = @project.admin_group.users.first
    assert(admin, "premise: project has an admin")
    @import.update!(user: admin)
    obs = import_obs(:minimal_unknown_obs)
    obs.update!(when: Date.new(2024, 6, 1))

    standardizer.standardize(obs, inat_id: "111222888")

    assert_includes(@project.observations.reload, obs)
    assert_empty(@import.reload.constraint_violation_obs_ids)
  end

  def test_admin_notes_join_keeps_the_slip_despite_violation
    admin = use_admin_importer
    native = observations(:coprinus_comatus_obs)
    native.update_column(:occurrence_id, nil)
    native.update!(field_slip: FieldSlip.find_or_create_by_code("OPEN-9020",
                                                                @user))
    limit_dates_to(native.when)
    @project.add_observation(native)
    obs = import_obs(:minimal_unknown_obs)
    obs.update!(user: admin, notes: { Other: "OPEN-9020" },
                when: native.when - 1.year)
    assert(@project.violates_constraints?(obs), "premise")

    standardizer.standardize(obs, inat_id: "111223001")

    slip = FieldSlip.find_by(code: "OPEN-9020")
    assert_equal(@project.id, slip.project_id,
                 "An admin import keeps the slip in the project")
    assert_includes(@project.observations.reload, obs)
    assert_includes(@project.observations, native)
  end

  def test_admin_reassign_keeps_a_violating_slip
    use_admin_importer
    obs = import_obs(:minimal_unknown_obs)
    slip = FieldSlip.find_or_create_by_code("EOL-9021", @user)
    obs.update!(field_slip: slip, when: Date.new(2024, 6, 1))
    limit_dates_to(Date.new(2020, 1, 1))
    assert(@project.violates_constraints?(obs), "premise")

    standardizer.standardize(obs, inat_id: "111223002")

    assert_equal(@project.id, slip.reload.project_id)
    assert_includes(@project.observations.reload, obs)
  end

  def test_notes_code_join_restores_the_previous_native_primary
    older, newer = [observations(:coprinus_comatus_obs),
                    observations(:agaricus_campestris_obs)].sort_by(&:id)
    [older, newer].each { it.update_column(:occurrence_id, nil) }
    older.update!(field_slip: FieldSlip.find_or_create_by_code("OPEN-9022",
                                                               @user))
    occurrence = older.reload.occurrence
    newer.update!(occurrence: occurrence)
    occurrence.update!(primary_observation: newer)
    obs = import_obs(:detailed_unknown_obs)
    obs.update!(notes: { Other: "slip OPEN-9022" })

    standardizer.standardize(obs, inat_id: "111223003")

    assert_equal(occurrence.id, obs.reload.occurrence_id)
    assert_equal(newer.id, occurrence.reload.primary_observation_id,
                 "The primary from before the join comes back")
  end

  # A field slip scan of one of the import's photos runs as a separate
  # job and can give the observation an occurrence after the importer
  # loaded it.
  def test_stale_observation_does_not_strand_a_scanned_occurrence
    inat_id = "987650002"
    native = native_with_slip(:coprinus_comatus_obs, code: "OPEN-9023",
                                                     citing: inat_id)
    obs = import_obs(:detailed_unknown_obs)
    stale = Observation.find(obs.id)
    FieldSlip::Attacher.attach(observation: Observation.find(obs.id),
                               code: "OPEN-9024", user: @user)
    scanned = obs.reload.occurrence_id
    assert(scanned, "premise: the scan gave the observation an occurrence")

    standardizer.standardize(stale, inat_id: inat_id)

    assert_equal(native.reload.occurrence_id, obs.reload.occurrence_id)
    assert_nil(Occurrence.find_by(id: scanned),
               "The scanned occurrence merges into the native's")
  end

  def test_reconcile_after_attach_reassigns_slip_and_membership
    obs = import_obs(:minimal_unknown_obs)
    slip = FieldSlip.find_or_create_by_code("EOL-9006", @user)
    obs.update!(field_slip: slip)

    Inat::ProjectSlipStandardizer.reconcile_after_attach(obs)

    assert_equal(@project.id, slip.reload.project_id)
    assert_includes(@project.observations.reload, obs)
  end

  def test_reconcile_after_attach_ignores_non_import_observations
    obs = observations(:minimal_unknown_obs)
    obs.update_column(:occurrence_id, nil)
    slip = FieldSlip.find_or_create_by_code("EOL-9007", @user)
    obs.update!(field_slip: slip)

    Inat::ProjectSlipStandardizer.reconcile_after_attach(obs)

    assert_not_equal(@project.id, slip.reload.project_id)
  end

  private

  def use_admin_importer
    admin = @project.admin_group.users.first
    assert(admin, "premise: project has an admin")
    @import.update!(user: admin)
    admin
  end

  # The project's dates cover only `date`, so any other date violates
  # them.
  def limit_dates_to(date)
    @project.update!(start_date: date, end_date: date)
  end
end
