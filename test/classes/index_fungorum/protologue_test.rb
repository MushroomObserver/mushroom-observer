# frozen_string_literal: true

require("test_helper")

class IndexFungorum::ProtologueTest < UnitTestCase
  include IndexFungorumStubHelpers
  include MycobankStubHelpers

  def setup
    super
    node = Nokogiri::XML(index_fungorum_xml("name_by_key_amanita_muscaria")).
           at_xpath("/NewDataSet/IndexFungorum")
    @record = IndexFungorum::Record.new(node)
    @mycobank = Mycobank::Record.new(
      JSON.parse(mycobank_json("name_search_amanita_muscaria"))["items"].first
    )
  end

  def protologue(mycobank: @mycobank)
    IndexFungorum::Protologue.new(record: @record, mycobank:,
                                  citation: @record.citation)
  end

  def marker
    IndexFungorum::Protologue::MARKER
  end

  def test_reference_from_mycobank
    assert_equal(
      "#{@mycobank.bibliography} #{@record.protologue_url} #{marker}",
      protologue.reference,
      "The reference should be MB's entry, then IF's link, then the marker"
    )
  end

  def test_reference_falls_back_to_citation
    assert_equal("#{@record.citation} #{marker}",
                 protologue(mycobank: nil).reference,
                 "Without an MB entry, the Name's citation should be used")
  end

  def test_merge_into_blank_references
    assert_equal(protologue.reference, protologue.merge(nil),
                 "Blank References should get the protologue alone")
  end

  def test_merge_puts_it_first
    refs = "Smith 2001. A book.\r\nJones 1999. Another."

    assert_equal("#{protologue.reference}\r\n#{refs}", protologue.merge(refs),
                 "The protologue should go first, the others after it")
  end

  def test_merge_combines_a_line_with_the_abbreviation
    refs = "Other ref\nEncycl. Méth. Bot. 1: 111 (1783) https://example.org/p"

    assert_equal(
      "#{@mycobank.bibliography} #{@record.protologue_url} " \
      "https://example.org/p #{marker}\nOther ref",
      protologue.merge(refs),
      "A line with the year and IF's abbreviation should be combined, " \
      "keeping its link"
    )
  end

  def test_merge_combines_a_line_with_the_full_title
    refs = "Lamarck 1783, Encyclopédie Méthodique Botanique, p. 111"

    assert_equal(protologue.reference, protologue.merge(refs),
                 "A line with the year and the full title should be combined")
  end

  def test_merge_keeps_another_protologue_line_second
    other = "Fries 1821. Syst. Mycol. #{marker}"
    refs = "Other ref\n#{other}"

    assert_equal("#{protologue.reference}\n#{other}\nOther ref",
                 protologue.merge(refs),
                 "A protologue line for another work should come second")
  end

  def test_long_runs_in_references_stay_fast
    refs = "#{"a" * 100_000} https://example.org/p#{"." * 100_000}"

    merged = Timeout.timeout(2) { protologue.merge(refs) }

    assert(merged.start_with?(protologue.reference),
           "Long runs of letters or punctuation should merge quickly")
  end

  def test_merge_is_unchanged_once_present
    refs = protologue.merge("Other ref")

    assert_equal(refs, protologue.merge(refs),
                 "Merging again should change nothing")
  end
end
