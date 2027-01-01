# frozen_string_literal: true

class Inat
  # Get one page of observations results from the iNat API,
  # https://api.inaturalist.org/v1/docs/#!/Observations/get_observations
  # returning a parsed JSON object.
  class PageParser
    include Inat::Constants

    attr_accessor :last_import_id

    delegate :inat_ids, to: :@import
    delegate :user, to: :@import

    def initialize(import, per_page: MAX_PER_PAGE)
      @import = import
      @per_page = per_page
      @last_import_id = 0
      return if import.adequate_constraints?

      # A belt-and-suspenders safety measure to prevent runaway imports
      raise(
        ArgumentError.new(
          "PageParser called with InatImport which lacks adequate constraints"
        )
      )
    end

    # Get next page of iNat API results, using per_page & id_above params.
    # https://api.inaturalist.org/v1/docs/#!/Observations/get_observations
    # NOTE: The `ids` parameter may be a comma-separated list of iNat obs
    # ids - that needs to be URL encoded to a string when passed as an arg here
    # because URI.encode_www_form deals with arrays by passing the same key
    # multiple times.
    # https://stackoverflow.com/a/11251654/3357635
    def next_page
      return next_id_list_page if id_list_mode?

      result = if url_mode?
                 next_url_request(id_above: @last_import_id)
               else
                 next_request(id: inat_ids, id_above: @last_import_id)
               end
      parse(result)
    end

    # Whether a page after `parsed_page` remains. iNat's count covers one
    # request, so an id list is done only when no listed id lies above
    # the cursor.
    def more_pages?(parsed_page)
      return remaining_ids.any? if id_list_mode?

      parsed_page["total_results"] >
        parsed_page["page"] * parsed_page["per_page"]
    end

    private

    def parse(result)
      return nil if response_bad?(result)
      return nil if result.body.blank?

      JSON.parse(result)
    end

    def id_list_mode?
      !url_mode? && inat_ids.present?
    end

    # An id list goes to iNat at most `per_page` ids at a time, the next
    # ones above the cursor, rather than the whole list in one URL. A
    # chunk whose ids are all filtered out (not fungi, say) returns no
    # results, so move past it and ask for the next. `total_results` is
    # replaced by the listed ids still ahead, an upper bound on what is
    # left to import.
    def next_id_list_page
      loop do
        chunk = remaining_ids.first(@per_page)
        return empty_page if chunk.empty?

        parsed = parse(next_request(id: chunk.join(","),
                                    id_above: @last_import_id))
        return nil unless parsed
        return with_remaining_total(parsed) if parsed["results"].present?

        @last_import_id = chunk.last
      end
    end

    def remaining_ids
      listed_ids.select { |id| id > @last_import_id }
    end

    def listed_ids
      @listed_ids ||= inat_ids.to_s.split(/[\s,]+/).grep(/\A\d+\z/).
                      map(&:to_i).uniq.sort
    end

    def with_remaining_total(parsed)
      parsed.merge("total_results" => remaining_ids.size)
    end

    def empty_page
      { "total_results" => 0, "page" => 1, "per_page" => @per_page,
        "results" => [] }
    end

    def url_mode?
      @import.inat_url.present?
    end

    def response_bad?(response)
      # nil when the request got no response: a timeout carries none, so
      # the rescues below hand back a nil `e.response`.
      response.nil? ||
        response.is_a?(::RestClient::RequestFailed) ||
        response.instance_of?(::RestClient::Response) && response.code != 200 ||
        # RestClient was happy, but the user wasn't authorized
        response.is_a?(Hash) && response[:status] == 401
    end

    # A timeout carries no response and so no status code, and "null"
    # tells the reader nothing. Name the failure instead, and say the
    # import stopped early: a page that failed to arrive is otherwise
    # indistinguishable from the last page, so the status page is the
    # only place the user learns there is more to fetch.
    def request_error(error, query_args)
      if error.response
        return { error: error.http_code, query: query_args.to_json }.to_json
      end

      :inat_import_request_failed.l(message: error.message)
    end

    def next_request(**args)
      query_args = base_query_args.merge(args)
      add_ownership_filter(query_args)
      headers = { authorization: "Bearer #{@import.token}", accept: :json }

      Inat::APIRequest.new(@import.token).
        request(path: "observations?#{query_args.to_query}", headers: headers)
    rescue ::RestClient::ExceptionWithResponse => e
      @import.add_response_error(request_error(e, query_args))
      e.response
    end

    # Build a request from the user-supplied URL query string, merged with
    # MO's required safety params. without_field and pagination params always
    # win; taxon_id falls back to IMPORTABLE_TAXON_IDS_ARG only when the user
    # did not supply a validated taxon filter.
    def next_url_request(id_above:)
      query_args = url_request_query_args(id_above: id_above)
      add_ownership_filter(query_args)
      headers = { authorization: "Bearer #{@import.token}", accept: :json }

      Inat::APIRequest.new(@import.token).
        request(path: "observations?#{query_args.to_query}", headers: headers)
    rescue ::RestClient::ExceptionWithResponse => e
      @import.add_response_error(request_error(e, query_args))
      e.response
    end

    def url_request_query_args(id_above:)
      args = Rack::Utils.parse_query(url_query).symbolize_keys
      # Honor the URL's id_above only for the first page (internal cursor
      # still at 0). After the first page the internal cursor takes over.
      effective_id_above = id_above.zero? ? args[:id_above].to_i : id_above
      # The confirm round-trip stores the normalized query string as a hidden
      # field, bypassing URLNormalizer. Strip MO-controlled keys defensively.
      strip_keys = Inat::URLNormalizer::STRIP_PARAMS.map(&:to_sym) + [:id]
      args.except!(*strip_keys)
      args.merge!(without_field_filter(ids_mode: false))
      args[:taxon_id] ||= IMPORTABLE_TAXON_IDS_ARG
      args.merge!(id_above: effective_id_above, per_page: @per_page,
                  order: "asc", order_by: "id")
      args
    end

    # An automatic import stores its search as a whole address, and a
    # form-made import stores the query string alone. Parsing the whole
    # address glues the address onto the first key, which iNat then
    # ignores.
    def url_query
      @import.inat_url.to_s.split("?", 2).last
    end

    def base_query_args
      {
        id: nil, id_above: nil, only_id: false, per_page: @per_page,
        order: "asc", order_by: "id",
        taxon_id: IMPORTABLE_TAXON_IDS_ARG
      }.merge(without_field_filter(ids_mode: inat_ids.present?))
    end

    # without_field excludes obs already carrying iNat's "Mushroom Observer
    # URL" field. Explicit id lists always re-check (the user pointed at
    # specific obs, and the importer's ExternalLink gate decides); query
    # modes re-check only when the user opted in via the recheck_all
    # checkbox (#4565 orphan reimport).
    def without_field_filter(ids_mode:)
      return {} if ids_mode || @import.recheck_all?

      BASE_FILTER_PARAMS
    end

    # When importing own observations: scope by user_login, no license filter.
    # When importing others' (superimporter) without skeletons: add
    # LICENSED_FILTER. This only trims how many observations iNat sends
    # back; ObservationImporter#unlicensed_other? is the check that stops an
    # unlicensed obs from another user from being imported, as
    # already_linked? (not the without_field filter) stops a duplicate.
    def add_ownership_filter(query_args)
      if @import.import_others
        # With skeletons on, unlicensed obss are imported (as skeletons),
        # so the query must not drop them.
        add_license_filter(query_args) unless @import.create_skeletons
      else
        query_args[:user_login] = @import.inat_username
      end
    end

    # A `license=` filter in the stored URL is kept, since it is already
    # narrower. A URL's `licensed=true` still gets LICENSED_FILTER, since it
    # matches obss with an empty license.
    def add_license_filter(query_args)
      return if query_args.key?(:license)

      query_args.merge!(LICENSED_FILTER)
    end
  end
end
