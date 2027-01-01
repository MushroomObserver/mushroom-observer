# frozen_string_literal: true

require "haversine"

class Inat
  # Imports the iNat records a foray Observation cites when MO holds no
  # copy of them, into the Project of the Observation's field
  # slip. The import's standardization then joins each copy to the
  # foray Observation's Occurrence, through the citation.
  #
  # A cited number is taken only when the iNat record is one MO
  # imports (a fungus or slime mold) and was seen when and near where
  # the foray Observation was. A typo in the number almost always names
  # some other record, and those two checks are what keep it out.
  # Every cited pair in the 2026 forays was within 2 days and 182 km.
  #
  # Runs as MO's importer account, with the service credential, like a
  # Project's automatic import. Each run gets an import record of its
  # own, told from the Project's automatic one by listing iNat ids.
  #
  # A run may carry the citations of many foray Observations in one
  # Project: the records are looked up 200 at a time and imported
  # together, so a repair costs a few requests rather than several for
  # each Observation.
  class CitedImport
    MAX_DAYS = 3
    MAX_KM = 250
    PER_REQUEST = 200

    def self.run(native, inat_ids) = new({ native => inat_ids }).run

    attr_reader :matching

    # citations: each foray Observation and the iNat ids it cites, all
    # Observations whose slips are in one Project.
    def initialize(citations, per_request: PER_REQUEST)
      @per_request = per_request
      @citations = citations.transform_values { |ids| ids.map(&:to_s).uniq }
      @inat_ids = @citations.values.flatten.uniq
      @matching = []
    end

    # Each cited id turned away for `native`, and why.
    def rejections_for(native)
      @rejections.to_h.filter_map do |(cited_by, id), reason|
        [id, reason] if cited_by == native
      end.to_h
    end

    # The ids cited by `native` that would be or were imported for it.
    def matching_for(native)
      (@citations.fetch(native, []) & @matching) -
        rejections_for(native).keys
    end

    # The import record, or nil when nothing was imported or could be.
    def run
      return unless ready?

      @matching = matching_ids
      record_rejections
      return if @matching.empty?

      credential = ServiceCredential.mint
      return unless credential.usable? || !InatImport.writes_back_by_default?

      import(credential.api_token)
    end

    # Which of the cited records would be imported; no import, no
    # credential.
    def check
      return [] unless project && importer

      @matching = matching_ids
    end

    private

    def ready?
      @inat_ids.any? && project && importer
    end

    def project
      native = @citations.keys.first
      native && native.occurrence&.field_slip&.project
    end

    def importer
      return @importer if defined?(@importer)

      @importer = User.find_by(login: Constants::IMPORTER_LOGIN)
    end

    def matching_ids
      @rejections = {}
      found = fetch.uniq { |obs| obs[:id].to_s }
      reject_missing(found) unless @lookup_failed
      found.select { |obs| take?(obs) }.map { |obs| obs[:id].to_s }
    end

    # An id iNat answered nothing for is a number nobody can see there.
    def reject_missing(found)
      (@inat_ids - found.map { |obs| obs[:id].to_s }).each do |id|
        reject(id, ->(_native) { :not_on_inat })
      end
    end

    # Taken when any foray Observation citing the record passes. Each
    # one it fails for records why, so a citation the import used for
    # another Observation still shows up for review.
    def take?(obs)
      id = obs[:id].to_s
      reject(id, ->(native) { rejection(native, obs) })
      citing(id).any? { |native| !@rejections.key?([native, id]) }
    end

    def reject(id, reason)
      citing(id).each do |native|
        why = reason.call(native)
        @rejections[[native, id]] = why if why
      end
    end

    def rejection(native, obs)
      return :no_taxon unless obs[:taxon]
      return :not_a_fungus unless obs.taxon_importable?
      return :no_date unless obs.observed_on_present?
      return :seen_too_far_apart_in_time unless near_in_time?(native, obs)

      :seen_too_far_away unless near_in_space?(native, obs)
    end

    def record_rejections
      @rejections.each do |(native, id), reason|
        FieldSlipReviewItem.record!(project: project, observation: native,
                                    kind: "citation", code: id,
                                    reason: reason)
      end
    end

    def fetch
      @inat_ids.each_slice(@per_request).with_index.flat_map do |ids, index|
        sleep(1) if index.positive? # iNat asks for one request a second
        fetch_page(ids)
      end
    end

    def fetch_page(ids)
      path = "observations?id=#{ids.join(",")}&per_page=#{ids.size}"
      body = APIRequest.new(nil).request(path: path, timeout: 30).body
      JSON.parse(body)["results"].map { |result| Obs.new(result.to_json) }
    rescue RestClient::Exception, JSON::ParserError, SocketError => e
      Rails.logger.warn("Inat::CitedImport: iNat lookup failed: #{e.message}")
      @lookup_failed = true
      []
    end

    def citing(id)
      @citations.filter_map { |native, ids| native if ids.include?(id) }
    end

    def near_in_time?(native, obs)
      native.when && (obs.when - native.when).abs <= MAX_DAYS
    end

    # A record either side holds no place for is not held against it:
    # the date and the citation still tie the two together.
    def near_in_space?(native, obs)
      here = native_point(native)
      return true unless here && obs.lat && obs.lng

      km = Haversine.distance(here[0], here[1], obs.lat.to_f,
                              obs.lng.to_f).to_meters / 1000
      km <= MAX_KM
    end

    def native_point(native)
      return [native.lat.to_f, native.lng.to_f] if native.lat

      native.location&.center
    end

    def import(token)
      record = InatImport.create!(
        user: importer, project: project, import_others: true,
        inat_ids: @matching.join(","), token: token, state: "Importing",
        started_at: Time.zone.now, create_skeletons: true
      )
      InatImportJob.perform_now(record, continuation: true)
      record
    end
  end
end
