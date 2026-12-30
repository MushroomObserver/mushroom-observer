# frozen_string_literal: true

# Reads Name records from the Index Fungorum web service. Both calls are
# plain HTTP GETs answering with XML.
#
#   client = IndexFungorum::Client.new
#   client.name_search("Amanita muscaria") # => [IndexFungorum::Record, ...]
#   client.name_by_key(161_267)            # => IndexFungorum::Record or nil
#
# Raises IndexFungorum::Error when the service cannot answer.
class IndexFungorum::Client
  BASE_URL = "https://www.indexfungorum.org/ixfwebservice/fungus.asmx"
  # Results are alphabetical, so the exact matches come
  # first; this leaves room for homonyms and orthographic variants.
  SEARCH_LIMIT = 25
  TIMEOUT = 20

  # A page waiting on IF wants a shorter wait than a background job.
  def initialize(timeout: TIMEOUT)
    @timeout = timeout
  end

  # Get name and author
  def name_search(text_name)
    records(get("NameSearch", SearchText: text_name,
                              AnywhereInText: "false",
                              MaxNumber: SEARCH_LIMIT))
  end

  # Get citation and classification data
  def name_by_key(record_number)
    records(get("NameByKey", NameKey: record_number)).first
  end

  private

  def get(operation, params)
    RestClient::Request.execute(
      method: :get, url: "#{BASE_URL}/#{operation}?#{params.to_query}",
      timeout: @timeout
    ).body
  rescue RestClient::Exception, SocketError, SystemCallError,
         OpenSSL::SSL::SSLError => e
    raise(IndexFungorum::Error.new("#{operation} failed: #{e.message}"))
  end

  def records(xml)
    Nokogiri::XML(xml) { |config| config.strict.nonet }.
      xpath("/NewDataSet/IndexFungorum").
      map { |node| IndexFungorum::Record.new(node) }
  rescue Nokogiri::XML::SyntaxError => e
    raise(IndexFungorum::Error.new("unreadable response: #{e.message}"))
  end
end
