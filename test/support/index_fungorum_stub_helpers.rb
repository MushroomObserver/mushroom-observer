# frozen_string_literal: true

# WebMock stubs for the Index Fungorum web service, answering with the
# recorded responses in test/index_fungorum/.
module IndexFungorumStubHelpers
  IF_BASE_URL = IndexFungorum::Client::BASE_URL

  def index_fungorum_xml(file)
    Rails.root.join("test/index_fungorum/#{file}.xml").read
  end

  def stub_if_name_search(text_name, file)
    stub_request(:get, "#{IF_BASE_URL}/NameSearch").
      with(query: hash_including("SearchText" => text_name)).
      to_return(status: 200, body: index_fungorum_xml(file))
  end

  def stub_if_name_by_key(record_number, file)
    stub_request(:get, "#{IF_BASE_URL}/NameByKey").
      with(query: { "NameKey" => record_number.to_s }).
      to_return(status: 200, body: index_fungorum_xml(file))
  end

  # The records in name_by_key_amanita_muscaria.xml and
  # name_search_amanita_muscaria.xml.
  def stub_if_amanita_muscaria
    stub_if_name_search("Amanita muscaria", "name_search_amanita_muscaria")
    stub_if_name_by_key(161_267, "name_by_key_amanita_muscaria")
  end
end
