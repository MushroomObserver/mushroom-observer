# frozen_string_literal: true

require("test_helper")

# The credential an unattended import writes its back-link with (#5831).
class InatServiceCredentialTest < UnitTestCase
  include Inat::Constants

  def api_token_url = "#{SITE}/users/api_token"

  def with_stored_token(value, &block)
    stored = Struct.new(:service_access_token).new(value)
    Rails.application.credentials.stub(:inat, stored, &block)
  end

  def test_a_stored_access_token_mints_a_jwt
    stub_request(:get, api_token_url).
      to_return(status: 200, body: { api_token: "jwt-for-the-pass" }.to_json)

    credential = with_stored_token("access-token") do
      Inat::ServiceCredential.mint
    end

    assert(credential.usable?)
    assert_equal("jwt-for-the-pass", credential.api_token)
    assert_nil(credential.problem)
  end

  # Nothing installed is a different thing from something refused: one
  # is setup left unfinished, the other is a credential to replace.
  def test_no_stored_token_says_so
    credential = with_stored_token(nil) { Inat::ServiceCredential.mint }

    assert_not(credential.usable?)
    assert_match(/no inat service access token is installed/i,
                 credential.problem)
  end

  def test_a_revoked_token_reads_as_revoked
    stub_request(:get, api_token_url).to_return(status: 401)

    credential = with_stored_token("revoked-token") do
      Inat::ServiceCredential.mint
    end

    assert_not(credential.usable?)
    assert_match(/revoked/i, credential.problem)
  end

  # Anything else iNaturalist answers with is reported as it stands:
  # the pass cannot tell a bad gateway from a changed endpoint, and
  # whoever reads #alerts can.
  def test_another_refusal_is_reported_as_inaturalist_put_it
    stub_request(:get, api_token_url).to_return(status: 503)

    credential = with_stored_token("access-token") do
      Inat::ServiceCredential.mint
    end

    assert_not(credential.usable?)
    assert_match(/would not mint a token/i, credential.problem)
    assert_match(/503/, credential.problem)
  end

  def test_an_answer_with_no_token_is_not_usable
    stub_request(:get, api_token_url).
      to_return(status: 200, body: {}.to_json)

    credential = with_stored_token("access-token") do
      Inat::ServiceCredential.mint
    end

    assert_not(credential.usable?)
    assert_match(/no token/i, credential.problem)
  end
end
