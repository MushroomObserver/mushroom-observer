# frozen_string_literal: true

require("test_helper")
require(Rails.root.join("script/restandardize_automatic_inat_imports").to_s)

# Finding and standardizing what an unattended import left unstandardized
# (#5850).
class RestandardizeAutomaticInatImportsTest < UnitTestCase
  def setup
    super
    @project = projects(:eol_project)
    @obs = observations(:minimal_unknown_obs)
    @import = InatImport.create!(user: users(:importer), project: @project,
                                 inat_username: nil, import_others: true,
                                 state: "Done")
    @obs.update_columns(inat_import_id: @import.id)
    ExternalLink.create!(user: users(:importer), target: @obs,
                         external_site: external_sites(:inaturalist),
                         external_id: "244212506", relationship: :import)
  end

  def run_script(*argv)
    out, _err = capture_io do
      AutomaticInatImportRestandardization.new(argv).run
    end
    out
  end

  def test_a_non_member_observation_is_found_and_named_with_its_inat_id
    out = run_script

    assert_match(/Observation #{@obs.id}/, out)
    assert_match(/iNat 244212506/, out)
    assert_match(/dry run/i, out)
  end

  def test_apply_standardizes_it_into_the_project
    run_script("--apply")

    assert(@project.observations.exists?(id: @obs.id),
           "standardizing adds the Observation to the project")
  end

  def test_a_member_observation_is_left_alone
    @project.add_observation(@obs)

    out = run_script

    assert_match(/every automatic import/i, out)
  end

  # Not a member on purpose: the project recorded it as violating its
  # constraints, so standardization did run.
  def test_a_recorded_constraint_violation_is_left_alone
    @import.add_constraint_violation_obs(@obs.id)

    out = run_script

    assert_match(/every automatic import/i, out)
  end

  def test_a_manual_import_is_left_alone
    @import.update!(inat_username: "someone", import_others: false)

    out = run_script

    assert_match(/every automatic import/i, out)
  end

  def test_an_unknown_argument_aborts
    assert_raises(SystemExit) { run_script("--aply") }
  end
end
