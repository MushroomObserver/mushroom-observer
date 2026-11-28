# frozen_string_literal: true

require("test_helper")

# Re-confirming saved iNat target lookups, and following a taxon
# iNaturalist has swapped.
class InatTargetRefreshJobTest < ActiveJob::TestCase
  include InatStubHelpers

  SWAPPED = 351_380
  REPLACEMENT = 1_525_548

  def setup
    super
    @project = projects(:rare_fungi_project)
    @name = names(:coprinus_comatus)
    @other = names(:agaricus_campestris)
    @location = locations(:burbank)
    stub_request(:get, inat_api_matcher("places")).
      to_return(status: 200, body: { results: [] }.to_json)
  end

  # ---- re-confirming -----------------------------------------------------

  def test_a_taxon_still_current_only_has_its_time_moved
    row = stale_row(@name, SWAPPED)
    stub_taxon_record(SWAPPED, is_active: true)

    InatTargetRefreshJob.perform_now

    row.reload

    assert_equal(SWAPPED, row.inat_id, "the id should be left as it is")
    assert_operator(row.checked_at, :>, 1.hour.ago)
  end

  def test_a_lookup_confirmed_today_is_not_asked_again
    row = InatTargetLookup.record(
      @name, SWAPPED, version: Inat::TargetSearch::TAXON_MATCHING_VERSION
    )

    InatTargetRefreshJob.perform_now

    assert_equal(row.checked_at.to_i, row.reload.checked_at.to_i)
    assert_not_requested(:get, inat_api_matcher("taxa/#{SWAPPED}"))
  end

  # ---- following a swap --------------------------------------------------

  def test_a_swapped_taxon_moves_to_its_replacement
    row = stale_row(@name, SWAPPED)
    stub_swap

    InatTargetRefreshJob.perform_now

    assert_equal(REPLACEMENT, row.reload.inat_id)
  end

  # Following a swap is a taxonomy question -- synonymizing the two
  # names and deprecating one is reviewed work -- so the job reports
  # the move and writes no Name and no target.
  def test_a_move_is_reported_and_mo_names_are_left_alone
    stale_row(@name, SWAPPED)
    stub_swap
    names = Name.count
    targets = @project.target_names.map(&:id).sort

    raised = perform_capturing_alerts.join(" ")

    assert_equal(names, Name.count)
    assert_equal(targets, @project.reload.target_names.map(&:id).sort)
    assert_match(/#{SWAPPED} -> #{REPLACEMENT}/o, raised)
    assert_match(/Collybia nuda/, raised)
  end

  # Three answers, because they call for three different things: MO
  # already tracks the replacement, MO has nothing to track under it,
  # or MO holds it where the project's targets do not reach.
  def test_a_move_to_a_name_mo_does_not_hold_says_so
    stale_row(@name, SWAPPED)
    stub_swap

    assert_match(/no MO Name "Collybia nuda"/,
                 perform_capturing_alerts.join(" "))
  end

  def test_a_move_inside_the_targets_synonyms_reads_as_tracked
    target = names(:lactarius_alpinus)
    stale_row(target, SWAPPED)
    stub_move_to(names(:lactarius_alpigenes).text_name)

    assert_match(/MO tracks both/, perform_capturing_alerts.join(" "))
  end

  def test_a_move_outside_the_targets_synonyms_reads_as_untracked
    stale_row(@name, SWAPPED)
    stub_move_to(@other.text_name)

    assert_match(/outside the target's synonyms/,
                 perform_capturing_alerts.join(" "))
  end

  # A split leaves no single replacement to follow.
  def test_a_split_taxon_becomes_a_miss
    row = stale_row(@name, SWAPPED)
    stub_taxon_record(SWAPPED, is_active: false,
                               current_synonymous_taxon_ids: [111, 222])

    InatTargetRefreshJob.perform_now

    assert_nil(row.reload.inat_id)
  end

  def test_a_replacement_inat_does_not_name_is_still_followed
    row = stale_row(@name, SWAPPED)
    stub_taxon_record(SWAPPED, is_active: false,
                               current_synonymous_taxon_ids: [REPLACEMENT])
    stub_request(:get, inat_api_matcher("taxa/#{REPLACEMENT}")).
      to_return(status: 200, body: { results: [] }.to_json)

    raised = perform_capturing_alerts.join(" ")

    assert_equal(REPLACEMENT, row.reload.inat_id,
                 "the id is the half that fixes the poll")
    assert_match(/did not name the replacement/, raised)
  end

  # ---- re-asking a miss --------------------------------------------------

  # Saved answers have no expiry, so a miss would stand for good
  # without this.
  def test_a_miss_is_asked_again_by_name
    row = stale_row(@name, false)
    stub_name_search(@name.text_name, 47_347)

    InatTargetRefreshJob.perform_now

    assert_equal(47_347, row.reload.inat_id)
  end

  # ---- the window the back-scan reopens ----------------------------------

  def test_a_swap_scans_back_to_when_the_row_was_last_confirmed
    since = 3.days.ago
    row = stale_row(@name, SWAPPED)
    row.update_column(:checked_at, since)
    stub_swap
    start_alerting
    stub_observations

    InatTargetRefreshJob.perform_now

    assert_requested(:get, inat_api_matcher("observations")) do |request|
      query = Rack::Utils.parse_query(URI(request.uri).query)
      query["taxon_id"] == REPLACEMENT.to_s &&
        Time.iso8601(query["updated_since"]).to_i == since.to_i
    end
  end

  # ---- housekeeping ------------------------------------------------------

  def test_a_row_whose_target_is_gone_is_dropped
    row = stale_row(@name, SWAPPED)
    row.update_columns(target_id: 0)

    InatTargetRefreshJob.perform_now

    assert_not(InatTargetLookup.exists?(row.id))
  end

  def test_a_refusal_stops_the_run_and_leaves_the_rest
    first = stale_row(@name, SWAPPED)
    second = stale_row(@other, 48_701)
    [first, second].each_with_index do |row, index|
      row.update_column(:checked_at, (index + 2).days.ago)
    end
    stub_request(:get, inat_api_matcher("taxa")).to_return(status: 429)

    InatTargetRefreshJob.perform_now

    assert_equal(SWAPPED, first.reload.inat_id)
    assert_equal(48_701, second.reload.inat_id)
    assert_operator(first.checked_at, :<, 1.day.ago,
                    "a refused row keeps its place in the staleness order")
  end

  def test_the_job_runs_on_the_paced_lookup_queue
    assert_enqueued_with(job: InatTargetRefreshJob, queue: "inat_lookups") do
      InatTargetRefreshJob.perform_later
    end
  end

  private

  # The job's alerts, which reach Slack in production and the job log
  # everywhere else. Same shape as InatAlertCycleJobTest uses.
  def perform_capturing_alerts
    raised = []
    job = InatTargetRefreshJob.new
    job.define_singleton_method(:alert) { |message, **| raised << message }
    job.perform_now
    raised
  end

  def stale_row(target, answer)
    row = InatTargetLookup.record(
      target, answer, version: Inat::TargetSearch.matching_version(target)
    )
    row.update_column(:checked_at, 2.days.ago)
    row
  end

  def stub_swap
    stub_move_to("Collybia nuda")
  end

  def stub_move_to(inat_name)
    stub_taxon_record(SWAPPED, is_active: false,
                               current_synonymous_taxon_ids: [REPLACEMENT])
    stub_taxon_record(REPLACEMENT, is_active: true, name: inat_name)
  end

  # One taxon as `GET /taxa/:id` returns it.
  def stub_taxon_record(inat_id, **attributes)
    taxon = { id: inat_id, name: "Lepista nuda", rank: "species",
              ancestor_ids: [Inat::Constants::FUNGI_TAXON_ID, inat_id] }.
            merge(attributes)
    stub_request(:get, inat_api_matcher("taxa/#{inat_id}")).
      to_return(status: 200, body: { results: [taxon] }.to_json)
  end

  def stub_name_search(text_name, inat_id)
    stub_request(
      :get,
      "#{Inat::Constants::API_BASE}/taxa?q=#{ERB::Util.url_encode(text_name)}" \
      "&per_page=5"
    ).to_return(status: 200,
                body: { results: [fungal_taxon(inat_id, text_name)] }.to_json)
  end

  # The back-scan reaches iNat only for a project that alerts, which
  # needs a site row, recipients, and a watermark.
  def start_alerting
    @project.update!(alert_recipient_ids: [users(:rolf).id])
    ProjectExternalSite.create!(project: @project,
                                external_site: external_sites(:inaturalist),
                                use_constraints: true)
    external_sites(:inaturalist).
      update_column(:last_alert_poll_at, 1.hour.ago)
  end

  def stub_observations
    stub_request(:get, inat_api_matcher("observations")).
      to_return(status: 200,
                body: { total_results: 0, results: [] }.to_json)
  end
end
