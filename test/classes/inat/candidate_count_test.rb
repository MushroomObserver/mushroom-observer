# frozen_string_literal: true

require("test_helper")

# How many iNat observations a project's saved configuration would bring
# in, counted without importing anything (#5416).
class Inat::CandidateCountTest < UnitTestCase
  include InatStubHelpers

  def setup
    super
    @project = projects(:eol_project)
    @site = external_sites(:inaturalist)
  end

  # Persisted, since the count is stored on the row.
  def project_site(**args)
    ProjectExternalSite.create!(project: @project, external_site: @site,
                                **args)
  end

  def stub_count(query_fragment, total)
    stub_request(:get, inat_api_matcher("observations")).
      with(query: hash_including(query_fragment)).
      to_return(status: 200, body: { total_results: total }.to_json)
  end

  # Asks iNat and stores what it answers, which is what the job does.
  def candidates_for(**args)
    Inat::CandidateCount.ask(project_site: project_site(**args))
  end

  # Neither shape set means every fungus on iNat, which is not a number
  # worth showing; the page says so instead.
  def test_nothing_configured_has_no_number
    candidates = candidates_for

    assert_not(candidates.configured)
    assert_nil(candidates.total)
  end

  def test_a_sister_project_on_its_own
    stub_count({ "project_id" => "303327" }, 338)
    candidates = candidates_for(remote_project_id: "303327")

    assert(candidates.configured)
    assert_equal(338, candidates.total)
  end

  # Whatever else is set, MO imports fungi and slime moulds.
  def test_a_sister_project_is_still_filtered_to_importable_taxa
    stub_count({ "taxon_id" =>
                 Inat::Constants::IMPORTABLE_TAXON_IDS_ARG }, 338)

    assert_equal(338, candidates_for(remote_project_id: "303327").total)
  end

  # What MO already holds is left out, so the number is what remains to
  # import rather than what exists.
  def test_the_count_excludes_what_mo_already_imported
    stub_count({ "without_field" =>
                 Inat::Constants::MO_URL_OBSERVATION_FIELD_NAME }, 12)

    assert_equal(12, candidates_for(remote_project_id: "303327").total)
  end

  def test_the_constraints_on_their_own
    @project.update!(location: locations(:burbank))
    stub_count({ "swlat" => locations(:burbank).south.to_s }, 236)

    assert_equal(236, candidates_for(use_constraints: true).total)
  end

  def test_the_constraints_narrow_a_sister_project
    @project.update!(location: locations(:burbank))
    stub_count({ "project_id" => "303327",
                 "swlat" => locations(:burbank).south.to_s }, 47)

    candidates = candidates_for(remote_project_id: "303327",
                                use_constraints: true)

    assert_equal(47, candidates.total)
  end

  # An unfollowed constraint is not part of the search.
  def test_unfollowed_constraints_do_not_narrow
    @project.update!(location: locations(:burbank))
    stub_count({ "project_id" => "303327" }, 338)

    assert_equal(338, candidates_for(remote_project_id: "303327").total)
  end

  def test_inat_not_answering_is_no_number_rather_than_a_wrong_one
    stub_request(:get, inat_api_matcher("observations")).
      to_return(status: 500)
    candidates = candidates_for(remote_project_id: "303327")

    assert(candidates.configured)
    assert_nil(candidates.total)
  end

  # A target iNat does not know is left out of the search and named,
  # so an admin can see why a number is bigger than the project means.
  def test_unresolved_targets_ride_along_with_the_count
    project = projects(:rare_fungi_project)
    stub_request(:get, inat_api_matcher("taxa")).
      to_return(status: 200, body: { results: [] }.to_json)
    stub_request(:get, inat_api_matcher("places")).
      to_return(status: 200, body: { results: [] }.to_json)
    stub_count({ "taxon_id" =>
                 Inat::Constants::IMPORTABLE_TAXON_IDS_ARG }, 9_999)
    save_inat_lookups(project)
    site = ProjectExternalSite.create!(project: project,
                                       external_site: @site,
                                       use_constraints: true)

    candidates = Inat::CandidateCount.ask(project_site: site)

    assert_equal(9_999, candidates.total,
                 "Lookups that all answered should give a count")
    assert_not(candidates.incomplete?, "Every target is looked up")
    assert_equal(project.target_names.map(&:text_name),
                 candidates.unresolved_names)
    assert_equal(project.target_locations.map(&:name),
                 candidates.unresolved_locations)
  end

  # A count of only the targets with a saved lookup would be a number
  # for a different search. Nothing is looked up while the page waits.
  def test_targets_with_no_saved_lookup_give_no_number
    project = projects(:rare_fungi_project)
    site = ProjectExternalSite.create!(project: project,
                                       external_site: @site,
                                       use_constraints: true)

    candidates = Inat::CandidateCount.ask(project_site: site)

    assert(candidates.incomplete?, "No target has a saved lookup")
    assert_equal(0, candidates.looked_up, "No target has a saved lookup")
    assert_equal(project.target_names.size + project.target_locations.size,
                 candidates.targets, "Every target should be counted")
    assert_nil(candidates.total, "An incomplete lookup should have no count")
    assert_not_requested(:get, inat_api_matcher("observations"))
    assert_not_requested(:get, inat_api_matcher("taxa"))
  end

  # Without the constraints, no target lookup is needed for a count.
  def test_unfollowed_constraints_need_no_lookups
    project = projects(:rare_fungi_project)
    stub_count({ "project_id" => "303327" }, 338)
    site = ProjectExternalSite.create!(project: project,
                                       external_site: @site,
                                       remote_project_id: "303327")

    candidates = Inat::CandidateCount.ask(project_site: site)

    assert_not(candidates.incomplete?,
               "A search not following the constraints needs no lookups")
    assert_equal(338, candidates.total, "The count should be shown")
  end

  def test_an_unconfigured_row_has_no_unresolved_targets
    candidates = candidates_for

    assert_empty(candidates.unresolved_names)
    assert_empty(candidates.unresolved_locations)
  end

  # What a page reads: the stored number and its date, no network
  # (#5729).
  def test_a_page_reads_the_stored_number_and_asks_inat_nothing
    stub_count({ "project_id" => "303327" }, 338)
    site = project_site(remote_project_id: "303327")

    Inat::CandidateCount.ask(project_site: site)
    assert_requested(:get, inat_api_matcher("observations"), times: 1)
    assert_equal(338, site.reload.candidate_count)
    assert_not_nil(site.candidate_count_checked_at)

    candidates = Inat::CandidateCount.for(project_site: site)

    assert_equal(338, candidates.total)
    assert_equal(site.candidate_count_checked_at, candidates.checked_at)
    assert_requested(:get, inat_api_matcher("observations"), times: 1)
  end

  # A refusal leaves the number and its date as they were, so the page
  # keeps saying when what it shows was answered.
  def test_a_refusal_leaves_the_stored_number_alone
    site = project_site(remote_project_id: "303327")
    site.record_candidate_count(338)
    checked = site.candidate_count_checked_at
    stub_request(:get, inat_api_matcher("observations")).
      to_return(status: 500)

    candidates = Inat::CandidateCount.ask(project_site: site)

    assert_equal(338, candidates.total)
    assert_equal(checked, candidates.checked_at)
  end

  # A changed source shape describes a different search, so the number
  # stored under the old one is not an answer to the new question.
  def test_a_changed_search_forgets_the_stored_number
    site = project_site(remote_project_id: "303327")
    site.record_candidate_count(338)

    site.update!(remote_project_id: "999999")

    assert_nil(site.reload.candidate_count)
    assert_nil(site.candidate_count_checked_at)
  end
end
