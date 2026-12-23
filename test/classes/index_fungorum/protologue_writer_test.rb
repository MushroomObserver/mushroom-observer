# frozen_string_literal: true

require("test_helper")

class IndexFungorum::ProtologueWriterTest < UnitTestCase
  include IndexFungorumStubHelpers

  def setup
    super
    node = Nokogiri::XML(index_fungorum_xml("name_by_key_amanita_muscaria")).
           at_xpath("/NewDataSet/IndexFungorum")
    record = IndexFungorum::Record.new(node)
    @protologue = IndexFungorum::Protologue.new(
      record:, mycobank: nil, citation: record.citation
    )
  end

  def write(name)
    IndexFungorum::ProtologueWriter.new(name, @protologue).write
  end

  def test_creates_a_public_default_description
    name = names(:amanita)
    assert_nil(name.description, "Fixture should have no Description")

    description = write(name)

    assert_equal(description, name.reload.description,
                 "The new Description should be the Name's default")
    assert(description.fully_public?,
           "The new Description should be public to read and write")
    assert_equal(@protologue.reference, description.refs,
                 "The new Description should hold the protologue")
    assert_equal(User.admin, description.user,
                 "The new Description should be credited to the admin")
  end

  def test_puts_it_first_in_an_existing_description
    name = names(:coprinus_comatus)
    description = name.description
    description.update!(refs: "Smith 2001. A book.")

    write(name)

    assert_equal("#{@protologue.reference}\nSmith 2001. A book.",
                 description.reload.refs,
                 "The protologue should go before the existing Reference")
  end

  def test_unchanged_references_are_not_saved
    name = names(:amanita)
    write(name)

    assert_nil(write(name.reload),
               "A second write should find nothing to change")
  end
end
