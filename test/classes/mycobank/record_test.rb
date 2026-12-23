# frozen_string_literal: true

require("test_helper")

class Mycobank::RecordTest < UnitTestCase
  include MycobankStubHelpers

  def records
    JSON.parse(mycobank_json("name_search_amanita_muscaria"))["items"].
      map { |item| Mycobank::Record.new(item) }
  end

  def test_fields
    record = records.first

    assert_equal(161_267, record.mycobank_nr,
                 "The MycoBank number should be Index Fungorum's")
    assert_equal("Amanita muscaria", record.text_name, "Wrong name")
  end

  def test_bibliography
    record = records.first

    assert_equal("Lamarck, J.B.A.P. de. 1783. Encyclopédie Méthodique, " \
                 "Botanique. 1(1):1-344", record.bibliography,
                 "Wrong bibliography entry")
    assert_equal("1783", record.bibliography_year, "Wrong year")
    assert_equal("Encyclopédie Méthodique, Botanique",
                 record.bibliography_journal, "Wrong journal")
  end

  def test_long_bibliography_stays_fast
    entry = "Smith, A. 1900. #{"Title " * 50_000}x"
    record = Mycobank::Record.new("bibliographyinfo" => [{ "name" => entry }])

    journal = Timeout.timeout(2) { record.bibliography_journal }

    assert_nil(journal, "An entry with no volume should give no journal")
  end

  def test_no_bibliography
    record = Mycobank::Record.new({})

    assert_nil(record.bibliography, "No entry should give nil")
    assert_nil(record.bibliography_year, "No entry should give no year")
  end

  def test_classification_uses_stated_ranks
    lines = records.first.classification_lines.to_h

    assert_equal(
      { "Genus" => "Amanita", "Order" => "Agaricales",
        "Phylum" => "Basidiomycota", "Class" => "Agaricomycetes",
        "Subphylum" => "Agaricomycotina", "Subclass" => "Agaricomycetidae",
        "Kingdom" => "Fungi", "Suborder" => "Pluteineae",
        "Family" => "Amanitaceae" },
      lines,
      "Each name should take the rank MycoBank states for it"
    )
    assert_not_includes(lines.values, "Dikarya",
                        "A subkingdom has no MO rank and should be dropped")
  end

  def test_classification_drops_names_mo_rejects
    data = { "classification" => [
      { "name" => "Agaricales", "rank" => "fam." },
      { "name" => "Fungi", "rank" => "regn." },
      { "name" => "Fungi", "rank" => "regn." }
    ] }

    assert_equal([%w[Kingdom Fungi]],
                 Mycobank::Record.new(data).classification_lines,
                 "A name whose ending misfits its rank, and a repeated " \
                 "rank, should be dropped")
  end
end
