# frozen_string_literal: true

class Inat
  # constants used in importing iNaturalist observations
  module Constants
    # Site for authorization and authentication requests
    # https://www.inaturalist.org/pages/api+reference#authorization_code_flow
    SITE = "https://www.inaturalist.org"

    # iNat calls this after iNat user authorizes MO to access their data.
    # https://www.inaturalist.org/pages/api+reference#authorization_code_flow
    # Differs in production vs. test & development environments
    # production redirects to webserver,
    # test & development redirect to the local server.
    REDIRECT_URI = Rails.configuration.redirect_uri

    # iNat's id and secret for the MO application.
    # Differ in production vs. test & development.
    # Safe-navigated so module load and stubs/jobs don't crash
    # when credentials can't be decrypted — e.g. CI runs for PRs
    # from forked repos, because GitHub Actions does not pass
    # repo secrets to workflows triggered by fork PRs. When
    # credentials are missing both end up nil; the OAuth stub
    # helper and InatImportJob#authenticate both pass them
    # through, so the WebMock body comparison still matches and
    # tests run end-to-end.
    APP_ID = Rails.application.credentials.inat&.id
    APP_SECRET = Rails.application.credentials.inat&.secret

    # URL to obtain authorization (an "Authorization Code")
    # to allow MO to access an iNat user's private data
    # https://www.inaturalist.org/pages/api+reference#authorization_code_flow
    INAT_AUTHORIZATION_URL =
      "#{SITE}/oauth/authorize?client_id=#{APP_ID}" \
      "&redirect_uri=#{REDIRECT_URI}&response_type=code".freeze

    # Shape of an iNat login: lowercase letters, digits, "_" and "-".
    LOGIN_PATTERN = /\A[a-z][a-z0-9_-]{0,39}\z/

    # The iNat API
    API_BASE = "https://api.inaturalist.org/v1"

    # The most results iNat returns per page, so also the most ids to ask
    # about in one request: a longer id list loses the overflow.
    MAX_PER_PAGE = 200

    # The APIKey#notes for the user's MO API Key used for iNat imports
    MO_API_KEY_NOTES = "inat import"

    # The account an unattended import acts as, rather than the
    # project's owner: the records it creates are MO's doing, and the
    # owner would otherwise need an API key in their account to make
    # them (#5845).
    IMPORTER_LOGIN = "importer"

    # The most observations MO will bring into one project from a
    # site, all-time. A flat ceiling rather than a per-project number:
    # the number exists to refuse a scale nobody planned for, and
    # letting a project raise its own would defeat it (#5853).
    IMPORT_CAP = 10_000

    # Limit results of iNat API requests to mushrooms & slime molds.
    # disable cop to facilitate comparing numbers to iNat url's & documentation
    FUNGI_TAXON_ID = 47170 # rubocop:disable Style/NumericLiterals
    MYCETOZOA_TAXON_ID = 47685 # rubocop:disable Style/NumericLiterals
    IMPORTABLE_TAXON_IDS = [FUNGI_TAXON_ID, MYCETOZOA_TAXON_ID].freeze
    IMPORTABLE_TAXON_IDS_ARG = IMPORTABLE_TAXON_IDS.join(",").freeze

    # iNat UI "iconic_taxa" values corresponding to IMPORTABLE_TAXON_IDS.
    # Used for the confirm form's UI-facing links, since iNat's
    # observations search UI has no taxon_id param.
    IMPORTABLE_ICONIC_TAXA = %w[Fungi Protozoa].freeze
    IMPORTABLE_ICONIC_TAXA_ARG = IMPORTABLE_ICONIC_TAXA.join(",").freeze

    MO_URL_OBSERVATION_FIELD_ID = 5005
    VOUCHER_NUMBERS_FIELD_ID = 2863
    # iNat's `field:` search filter matches on the field name, not id
    # (field:5005 returns nothing); this is the name of field 5005.
    MO_URL_OBSERVATION_FIELD_NAME = "Mushroom Observer URL"

    # Extracts the MO observation id from a "Mushroom Observer URL" field
    # value, tolerating the URL variants that appear in the wild (current,
    # /obs/, legacy /observer/show_observation/) and prefixes like
    # "DEAD LINK: " (#4565).
    MO_URL_FIELD_VALUE_ID_RE = %r{mushroomobserver\.org/
      (?:observations/|obs/|observer/show_observation/)?(\d+)}x

    # Filter params added to every iNat observation API request
    # to restrict results to observations eligible for import:
    BASE_FILTER_PARAMS = {
      # not already exported from or imported to MO
      # (field written by iNat's defunct Import from MO feature,
      # Pulk's mirror script, and ObservationImporter)
      without_field: MO_URL_OBSERVATION_FIELD_NAME
    }.freeze

    # A work-around because iNat has no "has a date" filter;
    # an arbitrarily early d1 approximates it.
    EARLIEST_DATE_FILTER = "1000-01-01"

    # iNat's observation license codes.
    LICENSE_CODES = %w[
      cc0 cc-by cc-by-nc cc-by-sa cc-by-nd cc-by-nc-sa cc-by-nc-nd
    ].freeze

    # Added when importing others' observations (superimporter, not own).
    # Lists the codes rather than `licensed: true`: iNat's `licensed`
    # filter includes obss whose license_code is "" (no license).
    LICENSED_FILTER = { license: LICENSE_CODES.join(",") }.freeze

    # MO adds this string + date to the description of iNat observation
    IMPORTED_BY_MO = "Imported by Mushroom Observer"

    # Used in the copyright line of the iNat snapshot
    OBS_COPYRIGHT_LABEL = "Observation ©"
    ALL_RIGHTS_RESERVED = "all rights reserved"
  end
end
