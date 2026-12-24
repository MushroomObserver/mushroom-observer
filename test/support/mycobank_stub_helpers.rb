# frozen_string_literal: true

# WebMock stubs for the MycoBank web service, answering with the recorded
# responses in test/mycobank/.
module MycobankStubHelpers
  MB_BASE_URL = Mycobank::Client::BASE_URL

  def mycobank_client
    Mycobank::Client.new(email: "mo-test@example.org", password: "secret")
  end

  def mycobank_json(file)
    Rails.root.join("test/mycobank/#{file}.json").read
  end

  def stub_mycobank_login
    stub_request(:post, "#{MB_BASE_URL}/connect/token").
      to_return(status: 200,
                body: { access_token: "test-token", expires_in: 3600,
                        token_type: "Bearer" }.to_json)
  end

  def stub_mycobank_search(text_name, file, status: 200)
    filter = "name startWith '#{text_name}'"
    body = if status == 200
             mycobank_json(file)
           else
             ""
           end
    # A lambda, since the query repeats the "include" key.
    stub_request(:get, lambda { |uri|
      search_url?(uri) && query_filter(uri) == filter
    }).to_return(status:, body:)
  end

  # WebMock adds the port, so compare host and path, not the whole URL.
  def search_url?(uri)
    base = URI(MB_BASE_URL)
    uri.host == base.host && uri.path == "#{base.path}/mycobank/taxonnames"
  end

  def query_filter(uri)
    URI.decode_www_form(uri.query.to_s).assoc("filter")&.last
  end

  # The record in name_search_amanita_muscaria.json.
  def stub_mycobank_amanita_muscaria
    stub_mycobank_login
    stub_mycobank_search("Amanita muscaria", "name_search_amanita_muscaria")
  end
end
