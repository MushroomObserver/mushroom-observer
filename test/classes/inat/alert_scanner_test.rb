# frozen_string_literal: true

require("test_helper")

# The alert half of the iNaturalist cycle (#5416).
class Inat::AlertScannerTest < UnitTestCase
  include ActiveJob::TestHelper
  include InatStubHelpers

  # The rare-fungi fixture is the shape alerting is for: target names
  # and target locations both set.
  def setup
    super
    @project = projects(:rare_fungi_project)
    @site = external_sites(:inaturalist)
    @site.update!(last_alert_poll_at: 1.hour.ago)
    @recipient = users(:mary)
    @coprinus = names(:coprinus_comatus)
    @burbank = locations(:burbank)
    stub_taxon_lookups
    stub_place_lookups
    save_inat_lookups(@project)
  end

  def stub_taxon_lookups
    stub_request(:get, inat_api_matcher("taxa")).
      to_return(lambda { |request|
        name = CGI.unescape(request.uri.query.to_s[/q=([^&]*)/, 1].to_s)
        { status: 200,
          body: { results: [fungal_taxon(taxon_id_for(name), name)] }.to_json }
      })
  end

  def taxon_id_for(name)
    name == @coprinus.text_name ? 47_347 : 48_701
  end

  def stub_place_lookups
    geojson = { "coordinates" =>
                [[[@burbank.west, @burbank.south],
                  [@burbank.east, @burbank.north]]] }
    stub_request(:get, inat_api_matcher("places")).
      to_return(status: 200,
                body: { results: [{ id: 962, name: "Burbank",
                                    bounding_box_geojson: geojson }] }.to_json)
  end

  # One observation as iNat returns it, inside Burbank and identified
  # as one of the project's target names.
  def observation(**overrides)
    { "id" => 12_345,
      "observed_on" => "2026-09-20",
      "location" => "#{@burbank.center_lat},#{@burbank.center_lng}",
      "identifications" => [identification] }.merge(overrides.stringify_keys)
  end

  def identification(id: 999, taxon_id: 47_347, current: true,
                     name: "Coprinus comatus", ancestor_ids: [])
    { "id" => id, "current" => current,
      "taxon" => { "id" => taxon_id, "name" => name,
                   "ancestor_ids" => ancestor_ids } }
  end

  def stub_observations(results)
    stub_request(:get, inat_api_matcher("observations")).
      to_return(status: 200,
                body: { results: results, total_results: results.size }.to_json)
  end

  # Alerting goes to whoever opted in, and whoever opted in is
  # recorded on the project (#5721), so a row that alerts needs a
  # subscriber there.
  def alerting_row(recipients: [@recipient], **args)
    @project.update!(alert_recipient_ids: recipients.map(&:id))
    ProjectExternalSite.create!(project: @project, external_site: @site,
                                use_constraints: true, **args)
  end

  def identified_at(time)
    observation("identifications" =>
                  [identification.merge("created_at" => time.iso8601)])
  end

  # An observation the project was told about when MO imported it.
  def held_observation
    held = observations(:coprinus_comatus_obs)
    ExternalLink.create!(user: @recipient, target: held,
                         external_site: @site, external_id: "12345")
    ProjectAlert.record_local(project: @project, observation: held,
                              target: held, proposal: { name: "Coprinus" },
                              target_name: @coprinus.text_name)
    held
  end

  def scan
    Inat::AlertScanner.new(site: @site).scan
  end

  def test_no_alerting_project_asks_inat_nothing
    assert_empty(scan)
    assert_not_requested(:get, inat_api_matcher("observations"))
  end

  # A target refresh reopens one window for one taxon when iNat moves a
  # saved id. The watermark has to stay where it is: advancing it to now
  # would step over whatever the ordinary poll has not reached.
  def test_a_windowed_scan_asks_for_one_taxon_and_leaves_the_watermark
    alerting_row
    stub_observations([observation])
    watermark = @site.last_alert_poll_at
    since = 3.days.ago

    Inat::AlertScanner.new(site: @site, since: since,
                           taxon_ids: [47_347]).scan

    assert_equal(watermark.to_i, @site.reload.last_alert_poll_at.to_i,
                 "a windowed scan must not move the watermark")
    assert_requested(:get, inat_api_matcher("observations")) do |request|
      query = Rack::Utils.parse_query(URI(request.uri).query)
      query["taxon_id"] == "47347" &&
        Time.iso8601(query["updated_since"]).to_i == since.to_i
    end
  end

  # A scan watches the targets with a saved lookup and asks iNat for
  # none itself. InatAlertCycleJob is what queues the missing ones.
  def test_targets_with_no_saved_lookup_are_not_watched
    InatTargetLookup.delete_all
    alerting_row
    WebMock.reset_executed_requests!

    assert_empty(scan, "With no saved lookup there is nothing to watch")
    assert_not_requested(:get, inat_api_matcher("taxa"))
  end

  # Alerting is opt-in, so a project nobody subscribed to asks iNat
  # nothing and mails no one.
  def test_a_project_with_no_recipients_sends_nothing
    alerting_row(recipients: [])
    stub_observations([observation])

    assert_empty(scan, "A project with nobody listed should mail no one")
  end

  def test_a_new_target_identification_alerts_the_recipients
    alerting_row
    stub_observations([observation])

    digests = scan

    assert_equal([@recipient], digests.keys)
    alert = digests.values.first.first

    assert_equal("Coprinus comatus", alert.name)
    assert_equal(@coprinus.text_name, alert.target_name)
    assert_equal(ProjectAlert::NEW_OBSERVATION, alert.kind)
    assert_equal(Date.parse("2026-09-20"), alert.observed_on)
    assert_equal("12345", alert.remote_observation_id)
  end

  # iNat's search includes a taxon's descendants, so a project watching
  # a genus hears about its species -- reported under the name the
  # project entered (#5677).
  def test_an_identification_below_a_target_taxon_alerts
    alerting_row
    stub_observations([observation(
      "identifications" => [identification(
        taxon_id: 384_733, name: "Coprinus comatus var. ovatus",
        ancestor_ids: [48_460, 47_170, 47_347]
      )]
    )])

    alert = scan.values.first.first

    assert_equal("Coprinus comatus var. ovatus", alert.name)
    assert_equal(@coprinus.text_name, alert.target_name)
  end

  # A temporary code applied to an observation a project holds is
  # what the coordinators confirm by hand, so it alerts even though
  # the project watches no
  # such name -- the row says it is untracked rather than adding it
  # (#5705).
  def test_an_untracked_identification_alerts_as_activity
    alerting_row
    stub_observations([observation])
    scan

    stub_observations([observation("identifications" => [provisional_ident])])
    alert = scan.values.first.first

    assert_equal("Russula sp-NY01", alert.name)
    assert_equal(@coprinus.text_name, alert.target_name)
    assert_equal(ProjectAlert::OTHER_ACTIVITY, alert.kind)
    assert(alert.provisional, "iNat marked the taxon provisional")
  end

  def provisional_ident
    identification(id: 1000, taxon_id: 123_456, name: "Russula sp-NY01").
      deep_merge("taxon" => { "provisional" => true })
  end

  # A confirming identification on an observation the project has
  # already been told about is activity, not news (#5677).
  def test_a_later_identification_is_other_activity
    alerting_row
    stub_observations([observation])
    scan
    stub_observations([observation(
      "identifications" => [identification(id: 1000)]
    )])

    alert = scan.values.first.first

    assert_equal(ProjectAlert::OTHER_ACTIVITY, alert.kind)
    assert_equal("12345", alert.remote_observation_id)
  end

  # An observation a project already holds was surfaced to it when it
  # was added, so an edit on iNaturalist is activity on it rather than
  # new -- whichever source wrote the row saying the project knows
  # about it.
  def test_an_observation_mo_already_holds_alerts_as_activity
    alerting_row
    held_observation
    stub_observations([observation])

    alert = scan.values.first.first

    assert_equal(ProjectAlert::OTHER_ACTIVITY, alert.kind)
    assert_equal(@coprinus.text_name, alert.target_name)
  end

  # An edit that is not an identification -- a data field filled in --
  # brings the observation back into the poll. Its newest
  # identification was made before the project was told, so it is not
  # what changed (#5878).
  def test_an_identification_older_than_the_last_alert_is_not_activity
    alerting_row
    held = held_observation
    stub_observations([identified_at(2.days.ago)])

    assert_empty(scan)
    assert_equal(1, ProjectAlert.where(project: @project).count,
                 "only the row saying the project holds #{held.id}")
  end

  def test_an_identification_made_since_the_last_alert_is_activity
    alerting_row
    held_observation
    stub_observations([identified_at(1.minute.from_now)])

    assert_equal(ProjectAlert::OTHER_ACTIVITY, scan.values.first.first.kind)
  end

  # The row is what says a project has been told, so a later edit to
  # the same observation is not a second alert.
  def test_an_identification_already_alerted_on_is_skipped
    alerting_row
    stub_observations([observation])
    scan

    assert_empty(scan)
    assert_equal(1, ProjectAlert.count)
  end

  # A withdrawn identification comes back with `current` false. An
  # alert is for something urgent to do; a name going away is not.
  def test_a_withdrawn_identification_does_not_alert
    alerting_row
    stub_observations([observation(
      "identifications" => [identification(current: false)]
    )])

    assert_empty(scan)
    assert_equal(0, ProjectAlert.count)
  end

  def test_an_identification_of_an_untracked_taxon_does_not_alert
    alerting_row
    stub_observations([observation(
      "identifications" => [identification(taxon_id: 1234)]
    )])

    assert_empty(scan)
  end

  def test_an_observation_outside_the_target_locations_does_not_alert
    alerting_row
    stub_observations([observation("location" => "10.0,10.0")])

    assert_empty(scan)
  end

  # iNat withholds the point for an obscured observation, and a rare
  # species is the case where an admin most wants to hear.
  def test_an_observation_without_coordinates_alerts
    alerting_row
    stub_observations([observation("location" => nil)])

    assert_equal(1, scan.values.first.size)
  end

  def test_an_observation_outside_the_project_dates_does_not_alert
    @project.update!(start_date: Date.parse("2026-01-01"),
                     end_date: Date.parse("2026-06-30"))
    alerting_row
    stub_observations([observation])

    assert_empty(scan)
  end

  # Switching alerting on is not a request to hear about last year.
  def test_the_first_cycle_seeds_the_watermark_and_sends_nothing
    @site.update!(last_alert_poll_at: nil)
    alerting_row
    stub_observations([observation])

    assert_empty(scan)
    assert_not_nil(@site.reload.last_alert_poll_at)
    assert_not_requested(:get, inat_api_matcher("observations"))
  end

  def test_the_watermark_advances_after_a_cycle
    alerting_row
    stub_observations([])
    before = @site.last_alert_poll_at

    scan

    assert_operator(@site.reload.last_alert_poll_at, :>, before)
  end

  # A target name applied to an observation MO already holds is still
  # news, so the importer's without_field filter has no place here.
  def test_the_poll_does_not_exclude_what_mo_already_holds
    alerting_row
    stub_observations([])
    scan

    assert_requested(:get, inat_api_matcher("observations")) do |request|
      request.uri.query.to_s.exclude?("without_field")
    end
  end

  # A project with no target locations has nothing selective to poll
  # for, so it is left out.
  def test_a_project_without_target_locations_does_not_alert
    @project.project_target_locations.destroy_all
    alerting_row

    assert_empty(scan)
    assert_not_requested(:get, inat_api_matcher("observations"))
  end

  # A project box narrows the target locations further, the way the
  # preview's query does.
  def test_an_observation_outside_the_project_box_does_not_alert
    @project.update!(location: locations(:albion))
    alerting_row
    stub_observations([observation])

    assert_empty(scan)
  end

  def test_an_observation_inside_both_the_box_and_a_target_location_alerts
    @project.update!(location: @burbank)
    alerting_row
    stub_observations([observation])

    assert_equal(1, scan.values.first.size)
  end

  # iNat dates are ISO strings; anything else is no date rather than a
  # broken cycle.
  def test_an_unreadable_date_is_no_date
    alerting_row
    stub_observations([observation("observed_on" => "N/A")])

    alert = scan.values.first.first

    assert_nil(alert.observed_on)
  end

  # A cycle that hits its page ceiling says so instead of walking iNat
  # for a quarter of an hour; what it did not read waits for the next
  # cycle.
  def test_a_poll_that_fills_every_page_reports_the_overflow
    alerting_row
    stub_observations([observation, observation("id" => 12_346)])
    scanner = Inat::AlertScanner.new(site: @site, page_size: 2, max_pages: 2)

    scanner.scan

    assert_equal(1, scanner.warnings.size)
    assert_match(/stopped at 2 pages/, scanner.warnings.first)
  end

  # Stamping the moment the cycle began would step over the pages it
  # did not reach. It resumes from the newest observation it read.
  def test_an_overflowing_poll_resumes_where_it_stopped
    alerting_row
    read = "2026-09-25T00:00:00+00:00"
    stub_observations([observation("updated_at" => read),
                       observation("id" => 12_346, "updated_at" => read)])
    Inat::AlertScanner.new(site: @site, page_size: 2, max_pages: 2).scan

    assert_equal(Time.zone.parse(read), @site.reload.last_alert_poll_at)
  end

  # A failed fetch is not an empty result: stamping over its window
  # would drop whatever was identified during it.
  def test_a_failed_poll_leaves_the_watermark_where_it_was
    alerting_row
    stub_request(:get, inat_api_matcher("observations")).
      to_return(status: 500)
    before = @site.last_alert_poll_at
    scanner = Inat::AlertScanner.new(site: @site)

    assert_empty(scanner.scan)
    assert_equal(before.to_i, @site.reload.last_alert_poll_at.to_i)
    assert_match(/stays open/, scanner.warnings.first)
  end

  # The pages that did arrive are still matched; the window reopening
  # only means those observations are read again next cycle.
  def test_a_poll_that_fails_partway_keeps_what_it_read
    alerting_row
    responses = [{ status: 200,
                   body: { results: [observation,
                                     observation("id" => 12_346)] }.to_json },
                 { status: 500 }]
    stub_request(:get, inat_api_matcher("observations")).
      to_return(responses)
    before = @site.last_alert_poll_at
    scanner = Inat::AlertScanner.new(site: @site, page_size: 2, max_pages: 2)

    digests = scanner.scan

    assert_equal(1, scanner.alerts_sent)
    assert_not_empty(digests)
    assert_equal(before.to_i, @site.reload.last_alert_poll_at.to_i)
  end

  # The site carries fields this cycle has no opinion about; stamping
  # the watermark shouldn't be blocked by one of them being invalid.
  def test_the_watermark_is_stamped_on_a_site_failing_validation
    alerting_row
    stub_observations([])
    @site.update_column(:base_url, "")
    before = @site.last_alert_poll_at

    scan

    assert_not_predicate(@site.reload, :valid?)
    assert_operator(@site.last_alert_poll_at, :>, before)
  end
end
