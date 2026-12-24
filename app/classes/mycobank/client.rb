# frozen_string_literal: true

# Read name records from the MycoBank web service, logging in with MO's
# MB account from credentials.mycobank (email, password).
#
#   client = Mycobank::Client.from_credentials
#   client.configured?                     # => false without credentials
#   client.name_search("Amanita muscaria") # => [Mycobank::Record, ...]
#
# Raises Mycobank::Error when the service cannot answer.
class Mycobank::Client
  BASE_URL = "https://webservices.bio-aware.com/westerdijk"
  # The same for every MycoBank account; the secret is empty.
  CLIENT_ID = "CBS"
  TIMEOUT = 20
  # Enough to reach every record with the searched name
  SEARCH_LIMIT = 25
  TOKEN_CACHE_KEY = "mycobank_access_token"
  # Expand linked records, including the classification.
  LINKS = "application/links+json"
  NETWORK_ERRORS = [RestClient::Exception, SocketError, SystemCallError,
                    OpenSSL::SSL::SSLError].freeze

  def self.from_credentials(timeout: TIMEOUT)
    creds = MO.classify_names_from_mycobank &&
            Rails.application.credentials.mycobank || {}
    new(email: creds[:email], password: creds[:password], timeout:)
  end

  def initialize(email:, password:, timeout: TIMEOUT)
    @email = email
    @password = password
    @timeout = timeout
  end

  def configured?
    @email.present? && @password.present?
  end

  def name_search(text_name)
    body = authorized_get("/mycobank/taxonnames", search_query(text_name))
    JSON.parse(body).fetch("items", []).
      map { |item| Mycobank::Record.new(item) }
  rescue JSON::ParserError => e
    raise(Mycobank::Error.new("unreadable response: #{e.message}"))
  end

  private

  def search_query(text_name)
    URI.encode_www_form(
      [["filter", "name startWith '#{text_name.delete("'")}'"],
       # Sorted by name, so records with only the searched name come before
       # longer names that share it as a prefix.
       %w[sortBy name], ["pageSize", SEARCH_LIMIT],
       %w[include mycobankNr], %w[include classification],
       %w[include synonymy], %w[include bibliographyinfo],
       %w[include yearOfEffectivePublication]]
    )
  end

  def authorized_get(path, query)
    begin
      request(path, query)
    # A cached token MycoBank no longer accepts gets one fresh login
    rescue RestClient::Unauthorized
      Rails.cache.delete(TOKEN_CACHE_KEY)
      request(path, query)
    end
  rescue *NETWORK_ERRORS => e
    raise(Mycobank::Error.new("#{path} failed: #{e.message}"))
  end

  def request(path, query)
    RestClient::Request.execute(
      method: :get, url: "#{BASE_URL}#{path}?#{query}", timeout: @timeout,
      headers: { authorization: "Bearer #{token}", accept: LINKS }
    ).body
  end

  def token
    Rails.cache.read(TOKEN_CACHE_KEY) || log_in
  end

  def log_in
    response = RestClient::Request.execute(
      method: :post, url: "#{BASE_URL}/connect/token", timeout: @timeout,
      payload: { grant_type: "password", username: @email,
                 password: @password, client_id: CLIENT_ID,
                 client_secret: "", scope: "mycobank" }
    )
    remember(JSON.parse(response.body))
  rescue *NETWORK_ERRORS, JSON::ParserError, KeyError => e
    raise(Mycobank::Error.new("login failed: #{e.message}"))
  end

  def remember(data)
    token = data.fetch("access_token")
    # A minute short of MycoBank's expiry, and at least a minute.
    lifetime = [data["expires_in"].to_i - 60, 60].max
    Rails.cache.write(TOKEN_CACHE_KEY, token, expires_in: lifetime)
    token
  end
end
