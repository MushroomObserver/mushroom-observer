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
    # A block, since the query repeats the "include" key.
    stub_request(:get, %r{\A#{MB_BASE_URL}/mycobank/taxonnames\?}o).
      with { |req| query_filter(req) == filter }.
      to_return(status:, body: status == 200 ? mycobank_json(file) : "")
  end

  def query_filter(request)
    URI.decode_www_form(request.uri.query).assoc("filter")&.last
  end

  # The record in name_search_amanita_muscaria.json.
  def stub_mycobank_amanita_muscaria
    stub_mycobank_login
    stub_mycobank_search("Amanita muscaria", "name_search_amanita_muscaria")
  end
end
