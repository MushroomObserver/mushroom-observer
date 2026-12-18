# frozen_string_literal: true

require("test_helper")

# Asks iNat how many observations an import would bring in, stores the
# number, and puts it on the page (#5729).
class InatCandidateCountJobTest < ActiveJob::TestCase
  include InatStubHelpers

  def setup
    super
    @project = projects(:eol_project)
    @site = project_site(remote_project_id: "303327")
  end

  def project_site(**args)
    ProjectExternalSite.create!(
      project: @project, external_site: external_sites(:inaturalist),
      importing: true, **args
    )
  end

  def disabled_text
    :project_sites_imports_disabled.l(
      cap: Inat::Constants::IMPORT_CAP
    ).as_displayed
  end

  def stub_count(total)
    stub_request(:get, inat_api_matcher("observations")).
      to_return(status: 200, body: { total_results: total }.to_json)
  end

  def test_it_stores_what_inat_answers
    stub_count(238)

    InatCandidateCountJob.perform_now(@site)

    assert_equal(238, @site.reload.candidate_count)
    assert_not_nil(@site.candidate_count_checked_at)
  end

  # The number goes to the panel and to the modal that turns
  # automatic importing on, which opens on a spinner.
  def test_it_replaces_the_count_on_the_page
    stub_count(238)
    streams = []
    Turbo::StreamsChannel.stub(
      :broadcast_replace_to,
      ->(*args, **opts) { streams << [args, opts] }
    ) do
      InatCandidateCountJob.perform_now(@site)
    end

    assert_equal(2, streams.size)
    args, opts = streams.first
    assert_equal([InatCandidateCountJob.stream(@project)], args)
    assert_equal(Views::Controllers::Projects::Candidates::REGION_ID,
                 opts[:target])
    region = Nokogiri::HTML5.fragment(opts[:html])
    assert_equal(:project_sites_candidates.t(count: 238).as_displayed,
                 region.at_css("p").text)
    assert_equal(
      Views::Controllers::Projects::AutoImports::Decision::REGION_ID,
      streams.second[1][:target]
    )
  end

  # The import button rides in the same region as the number: a
  # count landing is what turns importing on, so the page would
  # otherwise offer no import until a reload (#5853).
  def test_the_replaced_region_offers_the_import
    stub_count(238)
    @site.update_columns(importing: false)
    streams = []
    Turbo::StreamsChannel.stub(
      :broadcast_replace_to,
      ->(*_args, **opts) { streams << opts }
    ) do
      InatCandidateCountJob.perform_now(@site)
    end

    assert(@site.reload.importing?,
           "A count under the cap should turn importing on")
    region = Nokogiri::HTML5.fragment(streams.first[:html])
    assert_includes(region.text, :project_import_start.l)
    assert_not_includes(region.text, disabled_text)
  end

  # A count past the cap leaves them off, and says so in the same
  # breath as the number.
  def test_a_count_past_the_cap_states_imports_disabled
    stub_count(Inat::Constants::IMPORT_CAP + 1)
    streams = []
    Turbo::StreamsChannel.stub(
      :broadcast_replace_to,
      ->(*_args, **opts) { streams << opts }
    ) do
      InatCandidateCountJob.perform_now(@site)
    end

    assert_not(@site.reload.importing?)
    region = Nokogiri::HTML5.fragment(streams.first[:html])
    assert_includes(region.text, disabled_text)
    assert_not_includes(region.text, :project_import_start.l)
  end

  # Nowhere to store an answer, and no search to ask about.
  def test_it_queues_nothing_without_a_saved_configured_row
    assert_no_enqueued_jobs(only: InatCandidateCountJob) do
      InatCandidateCountJob.count_later(nil)
      InatCandidateCountJob.count_later(ProjectExternalSite.new)
      InatCandidateCountJob.count_later(
        ProjectExternalSite.create!(project: projects(:bolete_project),
                                    external_site:
                                      external_sites(:inaturalist))
      )
    end
  end

  def test_it_queues_for_a_saved_configured_row
    assert_enqueued_with(job: InatCandidateCountJob, args: [@site]) do
      InatCandidateCountJob.count_later(@site)
    end
  end
end
