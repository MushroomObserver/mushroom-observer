# frozen_string_literal: true

require("test_helper")

# The Name form's fill-in from Index Fungorum.
class NamesControllerCompletionTest < FunctionalTestCase
  include ActiveJob::TestHelper
  include IndexFungorumStubHelpers

  tests NamesController

  def setup
    super
    MO.complete_names = true
    stub_if_amanita_muscaria
    login(rolf.login)
  end

  def teardown
    MO.complete_names = false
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

  # A stored Amanita muscaria with no author, identifier or citation.
  def stored_name(citation: "")
    name = Name.new_name(Name.parse_name("Amanita muscaria").params.
                         merge(user: rolf, citation:))
    name.skip_notify = true
    name.save!
    name
  end

  def update_params(name, author:, **extra)
    params = create_params(author:, **extra)
    params[:name][:citation] = name.citation.to_s
    params[:name][:icn_id] = name.icn_id.to_s
    params.merge(id: name.id)
  end

  # Index Fungorum's Amanita muscaria records, without a protologue link.
  def stub_if_without_link
    { "NameSearch" => "name_search_amanita_muscaria",
      "NameByKey" => "name_by_key_amanita_muscaria" }.each do |path, file|
      body = index_fungorum_xml(file).gsub(%r{<CORRECTION>.*</CORRECTION>}, "")
      stub_request(:get, %r{fungus\.asmx/#{path}}).
        to_return(status: 200, body:)
    end
  end

  # Index Fungorum's citation with the user's link.
  def linked_citation
    muscaria_record.citation.sub(%r{https?://\S+}, "https://example.com/page/1")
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
    assert_select("input[name='completion[author]'][value='auto']" \
                  "[checked]", { count: 1 },
                  "Index Fungorum's author should be the default choice")
    assert_select("input[name='completion[author]'][value='mine']",
                  { count: 1 }, "The typed author should be offered")
    assert_select("input[name^='completion[icn_id]']", { count: 0 },
                  "A field left blank is filled without asking")
    assert_select("#name_icn_id[value='#{muscaria_record.record_number}']",
                  { count: 1 }, "The blank identifier should be filled in")
  end

  def test_choosing_index_fungorum
    perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
      post(:create, params: create_params(
        author: "L.", completion: { author: "auto" }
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
        author: "L.", completion: { author: "mine" }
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

  def test_edit_fills_blank_fields
    name = stored_name
    record = muscaria_record

    put(:update, params: update_params(name, author: record.author))
    name.reload

    assert_redirected_to(name_path(name.id))
    assert_equal(record.record_number, name.icn_id,
                 "The blank identifier should be filled")
    assert_equal(record.citation, name.citation,
                 "The blank citation should be filled")
  end

  def test_edit_differing_value_asks_the_user
    name = stored_name

    put(:update, params: update_params(name, author: "L."))

    assert_unprocessable
    assert_select("form[action='#{name_path(name.id)}']", { count: 1 },
                  "The Edit form should come back")
    assert_select("input[name='completion[author]'][value='auto']" \
                  "[checked]", { count: 1 },
                  "Index Fungorum's author should be the default choice")
    assert_select("input[name='completion[author]'][value='mine']",
                  { count: 1 }, "The typed author should be offered")
    assert(name.reload.author.blank?, "Nothing should be saved yet")
  end

  def test_edit_choice_keeps_the_other_typed_fields
    name = stored_name
    params = update_params(name, author: "L.")
    params[:name][:notes] = "Typed notes"
    params[:name][:deprecated] = "true"

    put(:update, params:)

    assert_unprocessable
    assert_select("textarea[name='name[notes]']", { text: "Typed notes" },
                  "The typed notes should come back with the choice")
    assert_select("select[name='name[deprecated]'] " \
                  "option[value='true'][selected]", { count: 1 },
                  "The chosen status should come back with the choice")
  end

  def test_change_email_reports_the_filled_identifier
    name = Name.new_name(Name.parse_name("Amanita xyzzyx").params.
                         merge(user: rolf))
    name.skip_notify = true
    name.save!
    params = update_params(name, author: "")

    perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
      put(:update, params:)
    end
    mail = ActionMailer::Base.deliveries.find do |delivery|
      delivery.subject.include?("Nontrivial Name Change")
    end

    assert_not_nil(mail, "Renaming should email the webmaster")
    assert_includes(mail.body.to_s,
                    "new identifier : #{muscaria_record.record_number}",
                    "The email should report the identifier completion filled")
  end

  def test_edit_keeping_the_typed_value_emails_the_webmaster
    name = stored_name

    perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
      put(:update, params: update_params(name, author: "L.",
                                               completion: { author: "mine" }))
    end

    assert_redirected_to(name_path(name.id))
    assert_equal("L.", name.reload.author, "The typed author should stand")
    assert_equal(muscaria_record.record_number, name.icn_id,
                 "The blank identifier should still be filled")
    assert_equal(1, override_emails.size, "The webmaster should be told")
  end

  def test_edit_does_not_ask_about_unchanged_fields
    stored = "Somewhere 1: 1 (1900)"
    name = stored_name(citation: stored)

    put(:update, params: update_params(name, author: muscaria_record.author))

    assert_redirected_to(name_path(name.id))
    assert_equal(stored, name.reload.citation,
                 "A citation the user left alone should be kept")
  end

  def test_edit_accepts_a_citation_link_index_fungorum_lacks
    stub_if_without_link
    name = stored_name
    params = update_params(name, author: muscaria_record.author)
    params[:name][:citation] = linked_citation

    perform_enqueued_jobs(only: ActionMailer::MailDeliveryJob) do
      put(:update, params:)
    end
    name.reload

    assert_redirected_to(name_path(name.id))
    assert_equal(linked_citation, name.citation,
                 "The typed citation should be saved without a question")
    assert_equal(muscaria_record.record_number, name.icn_id,
                 "The blank identifier should still be filled")
    assert_empty(override_emails, "The webmaster should not be told")
  end

  def test_edit_asks_about_a_citation_without_a_link
    stub_if_without_link
    name = stored_name
    params = update_params(name, author: muscaria_record.author)
    params[:name][:citation] = "Somewhere 1: 1 (1900)"

    put(:update, params:)

    assert_unprocessable
    assert_select("input[name='completion[citation]'][value='mine']",
                  { count: 1 }, "The typed citation should be offered")
  end

  def test_edit_asks_about_a_linked_citation_with_different_text
    stub_if_without_link
    name = stored_name
    params = update_params(name, author: muscaria_record.author)
    year = muscaria_record.year
    params[:name][:citation] = linked_citation.sub(year, year.next)

    put(:update, params:)

    assert_unprocessable
    assert_select("input[name='completion[citation]'][value='mine']",
                  { count: 1 }, "The typed citation should be offered")
  end

  def test_edit_asks_when_both_citations_have_links
    name = stored_name
    params = update_params(name, author: muscaria_record.author)
    params[:name][:citation] = linked_citation

    put(:update, params:)

    assert_unprocessable
    assert_select("input[name='completion[citation]'][value='mine']",
                  { count: 1 }, "The typed citation should be offered")
  end

  def test_create_accepts_a_citation_link_index_fungorum_lacks
    stub_if_without_link
    params = create_params
    params[:name][:citation] = linked_citation

    post(:create, params:)

    assert(created_name, "The Name should be created without a question")
    assert_equal(linked_citation, created_name.citation,
                 "The typed citation should be saved")
  end

  def test_edit_of_other_fields_fills_an_incomplete_name
    name = stored_name

    params = update_params(name, author: "")
    params[:name][:notes] = "Edited"
    put(:update, params:)
    name.reload

    assert_redirected_to(name_path(name.id))
    assert_equal("Edited", name.notes, "The notes should be saved")
    assert_equal(muscaria_record.author, name.author,
                 "The blank author should be filled")
  end

  def test_edit_of_other_fields_of_a_complete_name_skips_the_lookup
    record = muscaria_record
    name = stored_name(citation: record.citation)
    name.change_author(record.author)
    name.update!(icn_id: record.record_number)

    params = update_params(name, author: record.author)
    params[:name][:notes] = "Edited"
    put(:update, params:)

    assert_redirected_to(name_path(name.id))
    assert_not_requested(:get, %r{fungus\.asmx/})
    assert_equal("Edited", name.reload.notes, "The notes should be saved")
  end

  def test_turned_off
    MO.complete_names = false

    post(:create, params: create_params(author: "L."))

    assert_not_requested(:get, %r{fungus\.asmx/})
    assert(created_name, "The Name should be created")
  end
end
