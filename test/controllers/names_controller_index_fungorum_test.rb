# frozen_string_literal: true

require("test_helper")

# The Name form's fill-in from Index Fungorum.
class NamesControllerIndexFungorumTest < FunctionalTestCase
  include ActiveJob::TestHelper
  include IndexFungorumStubHelpers

  tests NamesController

  def setup
    super
    MO.complete_names_from_index_fungorum = true
    stub_if_amanita_muscaria
    login(rolf.login)
  end

  def teardown
    MO.complete_names_from_index_fungorum = false
    super
  end

  def muscaria_record
    node = Nokogiri::XML(index_fungorum_xml("name_by_key_amanita_muscaria")).
           at_xpath("/NewDataSet/IndexFungorum")
    IndexFungorum::Record.new(node)
  end

  def create_params(author: "", **extra)
    { name: { text_name: "Amanita muscaria", author:, icn_id: "",
              citation: "", rank: "Species", deprecated: "false" },
      **extra }
  end

  def created_name
    Name.find_by(text_name: "Amanita muscaria")
  end

  def override_emails
    ActionMailer::Base.deliveries.select do |mail|
      mail.subject.include?("Index Fungorum values overridden")
    end
  end

  def test_blank_fields_are_filled
    record = muscaria_record

    post(:create, params: create_params)

    assert(created_name, "The Name should be created without a question")
    assert_redirected_to(name_path(created_name.id))
    assert_equal(record.record_number, created_name.icn_id, "Wrong icn_id")
    assert_equal(record.author, created_name.author, "Wrong author")
    assert_equal(record.citation, created_name.citation, "Wrong citation")
  end

  def test_differing_value_asks_the_user
    assert_no_difference("Name.count", "Nothing should be created yet") do
      post(:create, params: create_params(author: "L."))
    end

    assert_unprocessable
    assert_select("form[data-turbo='true']")
    assert_select("input[name='index_fungorum[author]'][value='auto']" \
                  "[checked]", { count: 1 },
                  "Index Fungorum's author should be the default choice")
    assert_select("input[name='index_fungorum[author]'][value='mine']",
                  { count: 1 }, "The typed author should be offered")
    assert_select("input[name^='index_fungorum[icn_id]']", { count: 0 },
                  "A field left blank is filled without asking")
    assert_select("#name_icn_id[value='#{muscaria_record.record_number}']",
                  { count: 1 }, "The blank identifier should be filled in")
  end

  def test_choosing_index_fungorum
    perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
      post(:create, params: create_params(
        author: "L.", index_fungorum: { author: "auto" }
      ))
    end

    assert(created_name, "The Name should be created")
    assert_equal(muscaria_record.author, created_name.author,
                 "Index Fungorum's author should be used")
    assert_empty(override_emails, "Nothing was overridden")
  end

  def test_keeping_the_typed_value_emails_the_webmaster
    perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
      post(:create, params: create_params(
        author: "L.", index_fungorum: { author: "mine" }
      ))
    end

    assert(created_name, "The Name should be created")
    assert_equal("L.", created_name.author, "The typed author should stand")
    assert_equal(1, override_emails.size, "The webmaster should be told")
    mail = override_emails.first
    assert_equal([MO.webmaster_email_address], mail.to,
                 "The email should go to the webmaster")
    assert_match(muscaria_record.author, mail.body.to_s,
                 "The email should give Index Fungorum's author")
    assert_match("/names/#{created_name.id}", mail.body.to_s,
                 "The email should link the Name")
  end

  def test_unreachable_index_fungorum_does_not_block
    WebMock.reset!
    stub_request(:get, %r{fungus\.asmx/}).to_return(status: 503)

    post(:create, params: create_params(author: "L."))

    assert(created_name, "The Name should be created anyway")
    assert_equal("L.", created_name.author, "The typed author should stand")
  end

  def test_name_not_in_index_fungorum
    stub_if_name_search("Amanita muscaria", "name_search_none")

    post(:create, params: create_params(author: "L."))

    assert(created_name, "The Name should be created")
    assert_equal("L.", created_name.author, "The typed author should stand")
    assert_nil(created_name.icn_id, "Nothing should be filled")
  end

  def test_turned_off
    MO.complete_names_from_index_fungorum = false

    post(:create, params: create_params(author: "L."))

    assert_not_requested(:get, %r{fungus\.asmx/})
    assert(created_name, "The Name should be created")
  end
end
