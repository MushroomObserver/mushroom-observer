# frozen_string_literal: true

require("test_helper")

class Inat
  class PageParserTest < UnitTestCase
    include Inat::Constants

    def test_raises_if_not_own_import_has_no_username_or_ids
      import = inat_imports(:dick_inat_import).tap do |i|
        i.import_others = true
        i.inat_username = ""
        i.inat_ids = ""
      end

      assert_raises(ArgumentError) { PageParser.new(import) }
    end

    def test_does_not_raise_if_not_own_import_has_username
      import = inat_imports(:dick_inat_import).tap do |i|
        i.import_others = true
        i.inat_username = "some_user"
        i.inat_ids = ""
      end

      assert_nothing_raised { PageParser.new(import) }
    end

    def test_does_not_raise_if_not_own_import_has_ids
      import = inat_imports(:dick_inat_import).tap do |i|
        i.import_others = true
        i.inat_username = ""
        i.inat_ids = "123,456"
      end

      assert_nothing_raised { PageParser.new(import) }
    end

    def test_does_not_raise_if_not_own_import_has_url
      import = inat_imports(:dick_inat_import).tap do |i|
        i.import_others = true
        i.inat_username = ""
        i.inat_ids = ""
        i.inat_url = "project_id=291058"
      end

      assert_nothing_raised { PageParser.new(import) }
    end

    def test_url_request_query_args_merges_url_params
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058&place_id=5"
      end
      parser = PageParser.new(import)

      args = parser.send(:url_request_query_args, id_above: 0)

      assert_equal("291058", args[:project_id],
                   "URL param project_id should be in query args")
      assert_equal("5", args[:place_id],
                   "URL param place_id should be in query args")
    end

    # An automatic import stores the whole address, and the key after
    # the "?" is the one that sorts first: a Project's start date.
    def test_url_request_query_args_reads_a_whole_address
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "#{SITE}/observations?d1=2026-07-30&d2=2026-08-03"
      end
      parser = PageParser.new(import)

      args = parser.send(:url_request_query_args, id_above: 0)

      assert_equal("2026-07-30", args[:d1],
                   "The first parameter of an address should survive")
      assert_equal("2026-08-03", args[:d2])
    end

    def test_url_request_query_args_user_taxon_id_honored
      # A taxon_id in the stored URL was validated by TaxonValidator at submit
      # time; the job honors it rather than replacing it with IMPORTABLE_IDS.
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058&taxon_id=47170&without_field=something"
      end
      parser = PageParser.new(import)

      args = parser.send(:url_request_query_args, id_above: 0)

      assert_equal("47170", args[:taxon_id],
                   "User-supplied taxon_id from stored URL should be honored")
      assert_equal(
        "Mushroom Observer URL",
        args[:without_field],
        "MO without_field should override any without_field in user URL"
      )
    end

    def test_url_request_query_args_taxon_id_defaults_to_importable_ids
      # When no taxon_id in the URL, fall back to MO's importable taxa.
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058"
      end
      parser = PageParser.new(import)

      args = parser.send(:url_request_query_args, id_above: 0)

      assert_equal(
        Inat::Constants::IMPORTABLE_TAXON_IDS_ARG,
        args[:taxon_id],
        "taxon_id should fall back to IMPORTABLE_TAXON_IDS_ARG when absent"
      )
    end

    def test_url_request_query_args_strips_id_key
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058&id=123,456"
      end
      parser = PageParser.new(import)

      args = parser.send(:url_request_query_args, id_above: 0)

      assert_nil(args[:id],
                 "URL mode should not pass id filter (uses id_above instead)")
    end

    def test_url_request_query_args_strips_only_id_key
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058&only_id=true"
      end
      parser = PageParser.new(import)

      args = parser.send(:url_request_query_args, id_above: 0)

      assert_nil(args[:only_id],
                 "URL mode must not pass only_id — importer needs full JSON")
    end

    def test_url_request_query_args_strips_mo_controlled_keys_from_stored_query
      # Simulate a stored query string containing MO-controlled pagination keys.
      # taxon_id=9999 is preserved (validated at submit time); other MO keys
      # (page, per_page, order, order_by, without_field, only_id, ttl, id)
      # are stripped/overridden.
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058&taxon_id=9999&page=2&per_page=50" \
                     "&order=desc&order_by=created_at&without_field=foo" \
                     "&only_id=true&ttl=300&id=123"
      end
      parser = PageParser.new(import)

      args = parser.send(:url_request_query_args, id_above: 0)

      assert_equal("291058", args[:project_id],
                   "project_id should be preserved")
      assert_equal("9999", args[:taxon_id],
                   "taxon_id from stored URL is honored (validated at submit)")
      # Stripped and not re-set — must be nil
      [:page, :only_id, :ttl, :id].each do |key|
        assert_nil(args[key],
                   "#{key} should be stripped and not re-set")
      end
      # Overridden with MO's pagination values — user value must not win
      assert_equal(200, args[:per_page],
                   "per_page must be MO's value, not user-supplied 50")
      assert_equal("asc", args[:order],
                   "order must be MO's value, not user-supplied desc")
      assert_equal("id", args[:order_by],
                   "order_by must be MO's value, not user-supplied created_at")
    end

    def test_url_request_query_args_sets_pagination_params
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058"
      end
      parser = PageParser.new(import)

      args = parser.send(:url_request_query_args, id_above: 42)

      assert_equal(42, args[:id_above], "id_above should be set from argument")
      assert_equal(200, args[:per_page], "per_page should be 200")
      assert_equal("asc", args[:order], "order should be asc for pagination")
      assert_equal("id", args[:order_by],
                   "order_by should be id for pagination")
    end

    def test_base_query_args_import_all_includes_without_field
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_username = "some_user"
        i.inat_ids = ""
      end
      parser = PageParser.new(import)

      args = parser.send(:base_query_args)

      assert_equal("Mushroom Observer URL", args[:without_field],
                   "Import-all should filter by without_field by default")
    end

    def test_base_query_args_import_all_recheck_drops_without_field
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_username = "some_user"
        i.inat_ids = ""
        i.recheck_all = true
      end
      parser = PageParser.new(import)

      args = parser.send(:base_query_args)

      assert_nil(args[:without_field],
                 "recheck_all import-all must not filter by without_field")
    end

    def test_base_query_args_ids_mode_drops_without_field
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_username = "some_user"
        i.inat_ids = "123,456"
      end
      parser = PageParser.new(import)

      args = parser.send(:base_query_args)

      assert_nil(args[:without_field],
                 "Explicit id lists always re-check: no without_field filter")
    end

    def test_url_request_query_args_recheck_drops_without_field
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058&without_field=foo"
        i.recheck_all = true
      end
      parser = PageParser.new(import)

      args = parser.send(:url_request_query_args, id_above: 0)

      assert_nil(args[:without_field],
                 "recheck_all URL mode must not filter by without_field, " \
                 "and the user's own without_field is still stripped")
    end

    def test_add_ownership_filter_omits_license_when_creating_skeletons
      query_args = { taxon_id: IMPORTABLE_TAXON_IDS_ARG }

      ownership_filter(query_args, create_skeletons: true)

      assert_not(query_args.key?(:license),
                 "Import-others with skeletons must fetch unlicensed obss " \
                 "too, so it must not add a license filter")
    end

    def test_add_ownership_filter_adds_license_codes_when_absent
      query_args = { taxon_id: IMPORTABLE_TAXON_IDS_ARG }

      ownership_filter(query_args)

      assert_equal(LICENSED_FILTER[:license], query_args[:license],
                   "Should ask iNat for the license codes, which leave out " \
                   "an obs whose license is empty")
    end

    def test_add_ownership_filter_adds_license_codes_to_licensed_true
      query_args = { taxon_id: IMPORTABLE_TAXON_IDS_ARG, licensed: "true" }

      ownership_filter(query_args)

      assert_equal(LICENSED_FILTER[:license], query_args[:license],
                   "A URL's licensed=true also matches an obs whose license " \
                   "is empty, so the license codes are still added")
    end

    def test_add_ownership_filter_keeps_url_license
      query_args = { taxon_id: IMPORTABLE_TAXON_IDS_ARG, license: "cc0" }

      ownership_filter(query_args)

      assert_equal("cc0", query_args[:license],
                   "A URL's own license filter is narrower, so it is kept")
    end

    # The confirm page never lets this import run (expected count 0); if it
    # did, the license codes would leave nothing to fetch.
    def test_add_ownership_filter_adds_license_codes_to_licensed_false
      query_args = { taxon_id: IMPORTABLE_TAXON_IDS_ARG, licensed: "false" }

      ownership_filter(query_args)

      assert_equal("false", query_args[:licensed],
                   "licensed=false from the stored URL is left as is")
      assert_equal(LICENSED_FILTER[:license], query_args[:license],
                   "The license codes are added regardless")
    end

    def test_add_ownership_filter_sets_user_login_for_own_import
      import = inat_imports(:dick_inat_import).tap do |i|
        i.import_others = false
        i.inat_username = "some_user"
      end
      parser = PageParser.new(import)
      query_args = {}

      parser.send(:add_ownership_filter, query_args)

      assert_equal("some_user", query_args[:user_login],
                   "Own-import should scope by user_login")
      assert_nil(query_args[:license],
                 "Own-import must not add a license filter")
    end

    def test_next_page_url_mode_returns_parsed_json
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058"
      end
      parser = PageParser.new(import)
      body = { "results" => [], "total_results" => 0 }.to_json

      stub_request(:get, %r{api\.inaturalist\.org/v1/observations}).
        to_return(status: 200, body: body)

      result = parser.next_page

      assert_equal({ "results" => [], "total_results" => 0 }, result,
                   "next_page should return parsed JSON in URL mode")
    end

    def test_next_url_request_rescues_rest_client_exception
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058"
      end
      parser = PageParser.new(import)

      stub_request(:get, %r{api\.inaturalist\.org/v1/observations}).
        to_return(status: 401, body: '{"error":"Unauthorized"}')

      result = parser.next_page

      assert_nil(result,
                 "next_page should return nil when API returns an error")
      assert_not_empty(import.response_errors,
                       "API error should be logged to import.response_errors")
    end

    # A timeout is an ExceptionWithResponse whose response is nil, so the
    # rescue hands nil back to next_page. Without the guard, next_page
    # called `result.body` on that nil and raised mid-import.
    def test_next_page_returns_nil_when_the_request_times_out
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058"
      end
      parser = PageParser.new(import)

      stub_request(:get, %r{api\.inaturalist\.org/v1/observations}).to_timeout

      result = parser.next_page

      assert_nil(result, "A timed-out page should come back as nil")
    end

    # The status page is the only place the user learns the import
    # stopped short of the pages it had not fetched.
    def test_a_timed_out_page_is_reported_as_worth_retrying
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058"
      end
      parser = PageParser.new(import)

      stub_request(:get, %r{api\.inaturalist\.org/v1/observations}).to_timeout

      parser.next_page

      assert_match(/please try again/, import.response_errors,
                   "A failed request should tell the user to retry")
      assert_no_match(/"error":null/, import.response_errors,
                      "A response-less failure should not report a null code")
    end

    # A failure that did answer still reports its status code.
    def test_an_http_error_still_reports_its_code
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058"
      end
      parser = PageParser.new(import)

      stub_request(:get, %r{api\.inaturalist\.org/v1/observations}).
        to_return(status: 404, body: '{"error":"Not Found"}')

      parser.next_page

      assert_match(/404/, import.response_errors,
                   "An HTTP error should still log its status code")
    end

    def test_url_id_above_used_for_first_page
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058&id_above=500"
      end
      parser = PageParser.new(import)

      args = parser.send(:url_request_query_args, id_above: 0)

      assert_equal(500, args[:id_above],
                   "URL id_above should be used for the first page " \
                   "(internal cursor still at 0)")
    end

    def test_internal_id_above_overrides_url_on_subsequent_pages
      import = inat_imports(:dick_inat_import).tap do |i|
        i.inat_url = "project_id=291058&id_above=500"
      end
      parser = PageParser.new(import)

      args = parser.send(:url_request_query_args, id_above: 750)

      assert_equal(750, args[:id_above],
                   "Internal cursor should override URL id_above after " \
                   "the first page")
    end

    private

    # Runs PageParser#add_ownership_filter for an import of others' obss.
    def ownership_filter(query_args, create_skeletons: false)
      import = inat_imports(:dick_inat_import).tap do |i|
        i.import_others = true
        i.create_skeletons = create_skeletons
        i.inat_username = ""
        i.inat_ids = "123"
      end
      PageParser.new(import).send(:add_ownership_filter, query_args)
    end
  end
end
