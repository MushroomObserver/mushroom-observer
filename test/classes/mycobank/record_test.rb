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

  def test_year_and_bibliography
    record = Mycobank::Record.new(
      "yearOfEffectivePublication" => "2010",
      "bibliographyinfo" => [{ "name" => " Stud. Mycol.  65:1-60 " }]
    )

    assert_equal("2010", record.year, "Wrong year")
    assert_equal("Stud. Mycol. 65:1-60", record.bibliography,
                 "The bibliography should be the first reference, squished")
    assert_nil(Mycobank::Record.new({}).bibliography,
               "A record without a reference has no bibliography")
  end

  def test_synonymy
    record = Mycobank::Record.new(
      "mycobankNr" => 186_238,
      "synonymy" => {
        "currentName" => { "mycobankNr" => 843_211,
                           "yearOfEffectivePublication" => "2022" },
        "basionym" => { "mycobankNr" => 186_238 },
        "obligateSynonyms" => [{ "mycobankNr" => 100_185 }],
        "taxonSynonyms" => [{ "mycobankNr" => 101_484,
                              "secondLevel" => [{ "mycobankNr" => 450_473 }] }]
      }
    )

    assert_equal(843_211, record.current_name_nr, "Wrong current name")
    assert_equal({ 843_211 => "2022", 100_185 => nil, 101_484 => nil,
                   450_473 => nil },
                 record.synonyms,
                 "Synonyms should list every linked name but this one")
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
