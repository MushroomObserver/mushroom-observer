# frozen_string_literal: true

require("test_helper")

class IndexFungorum::RecordTest < UnitTestCase
  include IndexFungorumStubHelpers

  def records(file)
    Nokogiri::XML(index_fungorum_xml(file)).
      xpath("/NewDataSet/IndexFungorum").
      map { |node| IndexFungorum::Record.new(node) }
  end

  def test_fields_in_mo_form
    record = records("name_by_key_amanita_muscaria").first

    assert_equal(161_267, record.record_number, "Wrong record number")
    assert_equal("Amanita muscaria", record.text_name, "Wrong name")
    assert_equal("(L.) Lam.", record.author, "Wrong author")
    assert_equal("Legitimate", record.status, "Wrong status")
    assert(record.current?, "The record is IF's current name")
    assert_not(record.orthographic_variant?, "The record is no variant")
  end

  def test_citation_links_the_protologue
    record = records("name_by_key_amanita_muscaria").first

    assert_equal(
      "\"Encycl. Méth. Bot. (Paris) 1(1): 111\":" \
      "https://www.biodiversitylibrary.org/page/716703 (1783)",
      record.citation,
      "Citation should be in MO's form, linked to the protologue"
    )
  end

  def test_citation_without_volume
    record = records("name_by_key_amanita").first

    assert_equal(
      "\"Tent. disp. meth. fung. (Lipsiae): 65\":" \
      "https://www.biodiversitylibrary.org/page/29568291 (1797)",
      record.citation,
      "A citation with no volume puts the page after the location"
    )
  end

  def test_citation_drops_markup
    xml = index_fungorum_xml("name_by_key_amanita_muscaria").
          sub("<pubIMIAbbr>Encycl. Méth. Bot.",
              "<pubIMIAbbr>Encycl. Méth. &lt;i&gt;Bot.&lt;/i&gt;")
    node = Nokogiri::XML(xml).at_xpath("/NewDataSet/IndexFungorum")

    assert(IndexFungorum::Record.new(node).citation.
             start_with?("\"Encycl. Méth. Bot. (Paris)"),
           "Markup in the publication abbreviation should be dropped")
  end

  def test_citation_without_year
    xml = index_fungorum_xml("name_by_key_amanita_muscaria").
          sub(%r{<YEAR_x0020_OF_x0020_PUBLICATION>\d+</[^>]+>}, "")
    node = Nokogiri::XML(xml).at_xpath("/NewDataSet/IndexFungorum")

    assert_equal(
      "\"Encycl. Méth. Bot. (Paris) 1(1): 111\":" \
      "https://www.biodiversitylibrary.org/page/716703",
      IndexFungorum::Record.new(node).citation,
      "A citation without a year should end with the publication"
    )
  end

  def test_search_records_have_no_citation
    record = records("name_search_amanita_muscaria").first

    assert_nil(record.citation,
               "NameSearch has no publication abbreviation to cite")
  end

  def test_classification_lines
    record = records("name_by_key_amanita_muscaria").first

    assert_equal(
      [%w[Kingdom Fungi], %w[Phylum Basidiomycota],
       %w[Subphylum Agaricomycotina], %w[Class Agaricomycetes],
       %w[Subclass Agaricomycetidae], %w[Order Agaricales],
       %w[Family Amanitaceae]],
      record.classification_lines,
      "Classification should run from Kingdom to Family"
    )
  end

  def test_classification_drops_unplaced_ranks
    xml = index_fungorum_xml("name_by_key_amanita_muscaria").
          sub("<Family_x0020_name>Amanitaceae",
              "<Family_x0020_name>Incertae sedis")
    node = Nokogiri::XML(xml).at_xpath("/NewDataSet/IndexFungorum")
    lines = IndexFungorum::Record.new(node).classification_lines

    assert_not_includes(lines.map(&:first), "Family",
                        "An unplaced family should be left out")
  end

  def test_typification
    name_record, typification = records("name_search_melanopus").
                                sort_by(&:record_number)

    assert_not(name_record.typification?,
               "Record #{name_record.record_number} is the name's record")
    assert(typification.typification?,
           "Record #{typification.record_number} is a typification")
  end

  def test_typification_flagged_outside_typification_numbers
    name_record, typification = records("name_search_grifola").
                                sort_by(&:record_number)

    assert_not(name_record.typification?,
               "Record #{name_record.record_number} is the name's record")
    assert(typification.typification?,
           "Record #{typification.record_number} is flagged a typification")
  end

  def test_isonym
    original, isonym, invalid = records("name_search_leotia")

    assert_not(original.isonym?,
               "Record #{original.record_number} is the original")
    assert(isonym.isonym?, "Record #{isonym.record_number} is an isonym")
    assert_not(invalid.isonym?,
               "Record #{invalid.record_number} is not an isonym")
  end

  def test_homonyms_and_status
    amanitas = records("name_search_amanita")

    assert_equal([17_043, 17_044, 17_045], amanitas.map(&:record_number),
                 "The fixture holds three Amanita homonyms")
    assert_equal([false, false, true], amanitas.map(&:current?),
                 "Only Amanita Pers. is IF's current name")
    assert_equal("Illegitimate", amanitas.second.status,
                 "Amanita Adans. is illegitimate")
    assert_equal([true, false, true], amanitas.map(&:legitimate?),
                 "Amanita Dill. ex Boehm. and Amanita Pers. are legitimate")
  end
end
