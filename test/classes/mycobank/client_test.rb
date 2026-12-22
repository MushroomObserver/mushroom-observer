# frozen_string_literal: true

require("test_helper")

class Mycobank::ClientTest < UnitTestCase
  include MycobankStubHelpers

  def test_name_search
    stub_mycobank_amanita_muscaria

    records = mycobank_client.name_search("Amanita muscaria")

    assert_equal([161_267, 116_598], records.map(&:mycobank_nr),
                 "Every record in the response should be returned")
    assert_requested(:get, %r{/mycobank/taxonnames},
                     headers: { "Authorization" => "Bearer test-token",
                                "Accept" => Mycobank::Client::LINKS })
  end

  def test_logs_in_with_the_account
    stub_mycobank_amanita_muscaria

    mycobank_client.name_search("Amanita muscaria")

    assert_requested(:post, "#{MB_BASE_URL}/connect/token",
                     body: hash_including(
                       "grant_type" => "password",
                       "username" => "mo-test@example.org",
                       "password" => "secret",
                       "client_id" => Mycobank::Client::CLIENT_ID
                     ))
  end

  def test_refused_token_gets_one_fresh_login
    stub_mycobank_login
    stub_request(:get, %r{/mycobank/taxonnames}).
      to_return({ status: 401 },
                { status: 200,
                  body: mycobank_json("name_search_amanita_muscaria") })

    records = mycobank_client.name_search("Amanita muscaria")

    assert_equal(2, records.size, "The second try should succeed")
    assert_requested(:post, "#{MB_BASE_URL}/connect/token", times: 2)
  end

  def test_failed_login_raises
    stub_request(:post, "#{MB_BASE_URL}/connect/token").
      to_return(status: 400, body: { error: "invalid_grant" }.to_json)

    assert_raises(Mycobank::Error, "A refused login should raise") do
      mycobank_client.name_search("Amanita muscaria")
    end
  end

  def test_failed_search_raises
    stub_mycobank_login
    stub_mycobank_search("Amanita muscaria", nil, status: 503)

    assert_raises(Mycobank::Error, "A failed search should raise") do
      mycobank_client.name_search("Amanita muscaria")
    end
  end

  def test_unreadable_response_raises
    stub_mycobank_login
    stub_request(:get, %r{/mycobank/taxonnames}).
      to_return(status: 200, body: "<html>Service Unavailable")

    assert_raises(Mycobank::Error, "A response that is not JSON should " \
                                   "raise") do
      mycobank_client.name_search("Amanita muscaria")
    end
  end

  def test_configured
    assert(mycobank_client.configured?, "An email and password configure it")
    assert_not(Mycobank::Client.new(email: nil, password: nil).configured?,
               "No credentials should leave it unconfigured")
  end
end
