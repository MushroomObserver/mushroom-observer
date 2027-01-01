# frozen_string_literal: true

require("test_helper")

# The import half of the ten-minute cycle (#5416, #5831).
class InatImportPassTest < UnitTestCase
  include ActiveJob::TestHelper
  include InatStubHelpers

  def setup
    super
    @project = projects(:eol_project)
    @site = external_sites(:inaturalist)
    stub_count(16)
  end

  # Every run asks how many are waiting before it imports
  # anything, so a pass reaching a configured source asks this.
  def stub_count(total)
    stub_request(:get, inat_api_matcher("observations")).
      to_return(status: 200,
                body: { total_results: total }.to_json)
  end

  def auto_source(**args)
    ProjectExternalSite.create!(project: @project, external_site: @site,
                                importing: true, auto_import: true,
                                remote_project_id: "303327", **args)
  end

  def usable_credential
    Inat::ServiceCredential::Credential.new(api_token: "jwt", problem: nil)
  end

  def unusable_credential
    Inat::ServiceCredential::Credential.new(api_token: nil,
                                            problem: "no token installed")
  end

  def pass_with(credential, &block)
    Inat::ServiceCredential.stub(:mint, credential) do
      InatImportJob.stub(:perform_now, nil, &block)
    end
  end

  def run_pass
    Inat::ImportPass.run
  end

  # Nothing to do reads the same as a project held back unless the
  # pass says which it was.
  def test_no_project_asking_for_the_cycle_says_so
    pass = run_pass

    assert_equal(0, pass.started)
    assert_empty(pass.warnings)
    assert_match(/no project has automatic/i, pass.notes.join)
  end

  def test_no_configured_project_asks_inaturalist_nothing
    pass = Inat::ServiceCredential.stub(:mint, usable_credential) do
      run_pass
    end

    assert_equal(0, pass.started)
    assert_empty(pass.warnings)
    assert_equal(0, InatImport.where(project: @project).count,
                 "A pass with no importing project should write no " \
                 "import record")
  end

  # The back-link is what tells an iNaturalist observer their
  # observation is on MO, and what keeps the candidate search from
  # handing the same observation back, so a pass that cannot write it
  # imports nothing.
  # The records an unattended import creates belong to MO rather than
  # to whoever owns the project, so a pass with no importer account to
  # act as imports nothing instead of billing them to someone else.
  def test_no_importer_account_imports_nothing_and_says_why
    auto_source
    importer = users(:importer)
    importer.update!(login: "someone_else")

    pass = pass_with(usable_credential) { run_pass }

    assert_equal(0, pass.started)
    assert_match(/no importer account on mo/i,
                 pass.warnings.join)
    assert_nil(InatImport.find_by(project_id: @project.id),
               "A refused pass writes no import record")
  end

  def test_no_credential_imports_nothing_and_says_why
    auto_source

    pass = pass_with(unusable_credential) { run_pass }

    assert_equal(0, pass.started)
    assert_equal(["no token installed"], pass.warnings)
  end

  # The credential exists to write the back-link, so where no link is
  # written -- development -- a missing token holds nothing up, and the
  # batch reads iNaturalist's public records unauthenticated.
  def test_with_no_link_to_write_a_missing_token_stops_nothing
    auto_source
    ran = []

    Rails.env.stub(:development?, true) do
      Inat::ServiceCredential.stub(:mint, unusable_credential) do
        InatImportJob.stub(:perform_now, ->(*, **) { ran << :imported }) do
          pass = run_pass

          assert_empty(pass.warnings)
          assert_equal(1, pass.started)
        end
      end
    end

    assert_equal([:imported], ran)
    record = InatImport.find_by(project_id: @project.id)

    assert_nil(record.token, "an unauthenticated pass stores no token")
  end

  def test_a_configured_project_imports_under_the_service_token
    source = auto_source

    pass = pass_with(usable_credential) { run_pass }

    assert_equal(1, pass.started)
    assert_empty(pass.warnings)
    record = InatImport.find_by(project_id: source.project_id)
    assert_not_nil(record, "The pass should keep an import record for " \
                           "the project")
    assert_equal("jwt", record.token)
    assert_equal("Importing", record.state)
    assert_equal(users(:importer), record.user,
                 "An automatic import acts as MO's importer account, " \
                 "not as the project's owner")
    assert(record.import_others,
           "A project's import covers its participants' observations")
    assert_match("project_id=303327", record.inat_url)
  end

  # One record per project, so its counters and log read as the history
  # of that project's automatic imports.
  def test_a_second_pass_reuses_the_record
    auto_source

    pass_with(usable_credential) { run_pass }
    first = InatImport.find_by(project_id: @project.id)
    pass_with(usable_credential) { run_pass }

    assert_equal(1, InatImport.where(project_id: @project.id).count)
    assert_equal(first.id, InatImport.find_by(project_id: @project.id).id)
  end

  # What the import recorded against itself reaches #alerts once per
  # project, rather than once per observation.
  def test_an_import_error_is_carried_out_of_the_pass
    auto_source
    recorder = lambda do |record, **|
      record.update!(response_errors: "iNat declined observation 12345")
    end

    pass = Inat::ServiceCredential.stub(:mint, usable_credential) do
      InatImportJob.stub(:perform_now, recorder) { run_pass }
    end

    assert_match(/iNat declined observation 12345/, pass.warnings.first)
  end

  # The configuration is validated when it is saved, so a row importing
  # from nothing is drift rather than a shape the form allows. Reported
  # rather than searched for, since the search would be every fungus on
  # iNaturalist.
  # Enabling imports permits the arrangement and lets a project admin
  # import by hand. The cycle waits for the second choice (#5416).
  def test_a_project_that_has_not_asked_for_the_cycle_is_left_alone
    ProjectExternalSite.create!(project: @project, external_site: @site,
                                importing: true,
                                remote_project_id: "303327")

    pass = pass_with(usable_credential) { run_pass }

    assert_equal(0, pass.started)
    assert_empty(pass.warnings)
  end

  # The count decides per run, not once when a project admin turned
  # this on: what the search covers moves.
  def test_a_count_past_the_cap_turns_the_project_off_and_imports_nothing
    source = auto_source
    stub_count(Inat::Constants::IMPORT_CAP + 1)

    pass = pass_with(usable_credential) { run_pass }

    assert_equal(0, pass.started)
    assert_not(source.reload.auto_import?,
               "A count past the cap should hand the switch back")
    assert_match(/past/i, pass.warnings.join)
  end

  # A refusal leaves the last stored number in place, and that number
  # says nothing about what the search covers today.
  def test_no_count_from_inaturalist_holds_the_import
    source = auto_source
    source.update_columns(candidate_count: 16,
                          candidate_count_checked_at: 1.day.ago)
    stub_request(:get, inat_api_matcher("observations")).
      to_return(status: 503, body: "")

    pass = pass_with(usable_credential) { run_pass }

    assert_equal(0, pass.started)
    assert(source.reload.auto_import?,
           "No answer is not a reason to hand the switch back")
    assert_match(/gave no count/, pass.notes.join)
  end

  # A whole-search walk's continuation jobs hold the record until the
  # last one finishes; a batch started beside them would reset its
  # counters and walk from a cursor they have moved past.
  def test_a_walk_still_running_holds_the_next_batch
    source = auto_source
    InatImport.create!(project_id: source.project_id, user: @project.user,
                       import_others: true, state: "Importing",
                       walk_cursor: 4242)

    pass = pass_with(usable_credential) { run_pass }

    assert_equal(0, pass.started)
    assert_match(/already running/, pass.notes.join)
  end

  # The number a run asks for is the one the panel then shows.
  def test_a_run_stores_the_count_it_asked_for
    source = auto_source
    stub_count(42)

    pass_with(usable_credential) { run_pass }

    assert_equal(42, source.reload.candidate_count)
  end

  # A sweep spans cycles, so the next one picks the walk up where the
  # batch stopped rather than re-reading what it already walked past.
  def test_a_pass_resumes_from_the_walk_cursor
    source = auto_source
    InatImport.create!(project_id: source.project_id, user: @project.user,
                       import_others: true, walk_cursor: 4242)
    seen = []
    capture = ->(_record, **args) { seen << args }

    Inat::ServiceCredential.stub(:mint, usable_credential) do
      InatImportJob.stub(:perform_now, capture) { run_pass }
    end

    assert_equal([{ id_above: 4242, continuation: true,
                    single_batch: true }], seen)
    assert_equal(1, InatImport.where(project_id: @project.id).count)
  end

  # A target with no saved lookup would narrow the search to the
  # targets that have one, which is a different import, so the pass
  # asks for the lookup and leaves the import to a later cycle.
  def test_a_target_with_no_saved_lookup_is_asked_for_and_the_import_waits
    source = auto_source
    search = Inat::ProjectSearch.new(source)
    pass = nil

    search.stub(:complete?, false) do
      Inat::ServiceCredential.stub(:mint, usable_credential) do
        Inat::ProjectSearch.stub(:new, search) do
          assert_enqueued_with(job: InatTargetLookupJob,
                               args: [@project]) { pass = run_pass }
        end
      end
    end

    assert_equal(0, pass.started)
    assert_match(/waits on the target lookups/,
                 pass.notes.join)
    assert_empty(pass.warnings)
  end

  # One project's import failing cannot take the rest of the pass with
  # it, so what it raised is carried out as a warning.
  def test_a_failed_import_is_reported_and_the_pass_carries_on
    auto_source
    raiser = ->(*, **) { raise("iNaturalist timed out") }

    pass = Inat::ServiceCredential.stub(:mint, usable_credential) do
      InatImportJob.stub(:perform_now, raiser) { run_pass }
    end

    assert_match(/iNaturalist timed out/, pass.warnings.first)
  end

  def test_a_source_with_nothing_configured_is_reported
    auto_source.update_column(:remote_project_id, nil)

    pass = pass_with(usable_credential) { run_pass }

    assert_equal(0, pass.started)
    assert_match(/no source configured/, pass.warnings.first)
  end

  # Importing against a search iNaturalist cannot resolve would bring in
  # every fungus in the project's area and dates, which the manual
  # import refuses too.
  def test_unresolved_targets_hold_the_import
    source = auto_source
    search = Inat::ProjectSearch.new(source)
    search.stub(:complete?, true) do
      search.stub(:targets_resolved?, false) do
        search.stub(:unresolved_names, ["Hygrocybe conicoides"]) do
          pass = Inat::ServiceCredential.stub(:mint, usable_credential) do
            Inat::ProjectSearch.stub(:new, search) { run_pass }
          end

          assert_equal(0, pass.started)
          assert_match(/Hygrocybe conicoides/, pass.warnings.first)
        end
      end
    end
  end
end
