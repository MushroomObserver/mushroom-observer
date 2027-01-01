# frozen_string_literal: true

class Inat
  # The credential an unattended import writes with (#5831).
  #
  # A manual import borrows the short-lived JWT of the person who
  # started it. A cycle has nobody signed in at iNaturalist, so it
  # writes as MO's service account: a stored OAuth access token, which
  # lives until revoked, and a JWT minted from it per pass.
  class ServiceCredential
    include Inat::Constants

    # api_token is nil whenever the pass cannot write, and problem says
    # why in the words #alerts should carry. A revoked token reads
    # differently from one that was never installed, since one is a
    # thing to fix and the other is a thing to finish setting up.
    Credential = Data.define(:api_token, :problem) do
      def usable? = api_token.present?
    end

    def self.mint = new.mint

    def mint
      return uninstalled if access_token.blank?

      token = jwt_from(access_token)
      return refused if token.blank?

      Credential.new(api_token: token, problem: nil)
    rescue ::RestClient::Unauthorized
      revoked
    rescue ::RestClient::ExceptionWithResponse => e
      Credential.new(api_token: nil,
                     problem: "iNaturalist would not mint a token for " \
                              "MO's service account: #{e.message}")
    end

    private

    def access_token
      Rails.application.credentials.inat&.service_access_token
    end

    def jwt_from(access_token)
      Inat::APIToken.new(app_id: nil, site: SITE, redirect_uri: nil,
                         secret: nil).
        trade_access_token_for_jwt_api_token(access_token)
    end

    def uninstalled
      Credential.new(
        api_token: nil,
        problem: "No iNat service access token is installed, so an " \
                 "automatic import has nothing to write its back-link " \
                 "with (see #5831)."
      )
    end

    def revoked
      Credential.new(
        api_token: nil,
        problem: "iNaturalist rejected MO's service access token. It " \
                 "reads as revoked; re-authorize the service account " \
                 "and install the new token (see #5831)."
      )
    end

    def refused
      Credential.new(
        api_token: nil,
        problem: "iNaturalist answered MO's service token request with " \
                 "no token."
      )
    end
  end
end
