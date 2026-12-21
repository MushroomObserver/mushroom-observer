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
  class CitedImport
    MAX_DAYS = 3
    MAX_KM = 250

    def self.run(native, inat_ids) = new(native, inat_ids).run

    attr_reader :matching

    def initialize(native, inat_ids)
      @native = native
      @inat_ids = inat_ids.map(&:to_s).uniq
      @matching = []
    end

    # The import record, or nil when nothing was imported or could be.
    def run
      return unless ready?

      @matching = matching_ids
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
      @native.occurrence&.field_slip&.project
    end

    def importer
      return @importer if defined?(@importer)

      @importer = User.find_by(login: Constants::IMPORTER_LOGIN)
    end

    def matching_ids
      fetch.select { |obs| matches?(obs) }.map { |obs| obs[:id].to_s }
    end

    def fetch
      path = "observations?id=#{@inat_ids.join(",")}" \
             "&per_page=#{@inat_ids.size}"
      body = APIRequest.new(nil).request(path: path, timeout: 30).body
      JSON.parse(body)["results"].map { |result| Obs.new(result.to_json) }
    rescue RestClient::Exception, JSON::ParserError, SocketError => e
      Rails.logger.warn("Inat::CitedImport: iNat lookup failed: #{e.message}")
      []
    end

    def matches?(obs)
      obs.importable? && near_in_time?(obs) && near_in_space?(obs)
    end

    def near_in_time?(obs)
      @native.when && (obs.when - @native.when).abs <= MAX_DAYS
    end

    # A record either side holds no place for is not held against it:
    # the date and the citation still tie the two together.
    def near_in_space?(obs)
      here = native_point
      return true unless here && obs.lat && obs.lng

      km = Haversine.distance(here[0], here[1], obs.lat.to_f,
                              obs.lng.to_f).to_meters / 1000
      km <= MAX_KM
    end

    def native_point
      return [@native.lat.to_f, @native.lng.to_f] if @native.lat

      @native.location&.center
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
