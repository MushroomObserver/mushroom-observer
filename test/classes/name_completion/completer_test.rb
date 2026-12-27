# frozen_string_literal: true

require("test_helper")

class NameCompletion::CompleterTest < UnitTestCase
  include IndexFungorumStubHelpers
  include MycobankStubHelpers

  def create_name(str)
    params = Name.parse_name(str).params.merge(user: rolf)
    name = Name.new_name(params)
    assert(name.save, "Could not create #{str}: #{name.dump_errors}")
    name
  end

  def complete(name, mycobank: Mycobank::Client.from_credentials)
    NameCompletion::Completer.new(name, mycobank:).complete
  end

  def muscaria_record
    node = Nokogiri::XML(index_fungorum_xml("name_by_key_amanita_muscaria")).
           at_xpath("/NewDataSet/IndexFungorum")
    IndexFungorum::Record.new(node)
  end

  def test_fills_blank_fields_of_a_species
    stub_if_amanita_muscaria
    name = create_name("Amanita muscaria")
    record = muscaria_record

    result = complete(name)
    name.reload

    assert_equal(:filled, result.outcome, "Expected the Name to be filled")
    assert_equal(record.record_number, name.icn_id, "Wrong icn_id")
    assert_equal(record.author, name.author, "Wrong author")
    assert_equal("Amanita muscaria #{record.author}", name.search_name,
                 "search_name should carry the new author")
    assert_equal(record.citation, name.citation, "Wrong citation")
    assert_equal(User.admin.id, name.versions.last.user_id,
                 "The edit should be credited to the admin")
  end

  def test_species_classification_goes_to_its_genus
    stub_if_amanita_muscaria
    genus = names(:amanita)
    assert_empty(genus.classification, "Fixture genus is unclassified")
    name = create_name("Amanita muscaria")

    complete(name)

    expected = "Domain: _Eukarya_\r\nKingdom: _Fungi_\r\n" \
               "Phylum: _Basidiomycota_\r\nSubphylum: _Agaricomycotina_\r\n" \
               "Class: _Agaricomycetes_\r\nSubclass: _Agaricomycetidae_\r\n" \
               "Order: _Agaricales_\r\nFamily: _Amanitaceae_"
    assert_equal(expected, genus.reload.classification,
                 "The genus should get IF's classification")
    assert_equal(expected, name.reload.classification,
                 "The genus should pass its classification to the species")
  end

  def test_classification_comes_from_mycobank
    stub_if_amanita_muscaria
    stub_mycobank_amanita_muscaria
    genus = names(:amanita)
    name = create_name("Amanita muscaria")

    complete(name, mycobank: mycobank_client)

    expected = "Domain: _Eukarya_\r\nKingdom: _Fungi_\r\n" \
               "Phylum: _Basidiomycota_\r\nSubphylum: _Agaricomycotina_\r\n" \
               "Class: _Agaricomycetes_\r\nSubclass: _Agaricomycetidae_\r\n" \
               "Order: _Agaricales_\r\nSuborder: _Pluteineae_\r\n" \
               "Family: _Amanitaceae_"
    assert_equal(expected, genus.reload.classification,
                 "The genus should get MycoBank's classification, which " \
                 "has a suborder Index Fungorum lacks")
    assert_equal(muscaria_record.author, name.reload.author,
                 "The author should still come from Index Fungorum")
  end

  def test_mycobank_failure_falls_back_to_index_fungorum
    stub_if_amanita_muscaria
    stub_mycobank_login
    stub_mycobank_search("Amanita muscaria", nil, status: 503)
    genus = names(:amanita)
    name = create_name("Amanita muscaria")

    log = with_captured_logger do
      complete(name, mycobank: mycobank_client)
    end

    assert_no_match("Suborder", genus.reload.classification,
                    "Index Fungorum's classification should be used")
    assert_match("Family: _Amanitaceae_", genus.classification,
                 "The genus should still be classified")
    assert_includes(log, "MycoBank lookup failed",
                    "The failure should be logged")
  end

  def test_mycobank_without_the_record_falls_back
    stub_if_amanita_muscaria
    stub_mycobank_login
    stub_request(:get, %r{/mycobank/taxonnames}).
      to_return(status: 200, body: { count: 0, items: [] }.to_json)
    genus = names(:amanita)
    name = create_name("Amanita muscaria")

    complete(name, mycobank: mycobank_client)

    assert_match(/Family: _Amanitaceae_\z/, genus.reload.classification,
                 "Index Fungorum's classification should be used")
  end

  def test_mycobank_without_credentials_is_not_asked
    stub_if_amanita_muscaria
    name = create_name("Amanita muscaria")

    complete(name,
             mycobank: Mycobank::Client.new(email: nil, password: nil))

    assert_not_requested(:post, %r{connect/token})
    assert_not_requested(:get, %r{/mycobank/})
  end

  def test_synonyms_left_alone_when_asked
    stub_if_amanita_muscaria
    name = create_name("Amanita muscaria")
    resolver = ->(**) { flunk("The synonym resolver should not run") }

    NameCompletion::SynonymResolver.stub(:new, resolver) do
      NameCompletion::Completer.new(name, resolve_synonyms: false).complete
    end

    assert_not_nil(name.reload.icn_id, "The Name should still be filled")
  end

  def test_existing_values_are_kept
    stub_if_amanita_muscaria
    name = create_name("Amanita muscaria")
    name.update!(citation: "Somewhere 1: 1 (1900)")

    complete(name)

    assert_equal("Somewhere 1: 1 (1900)", name.reload.citation,
                 "An existing citation should not be replaced")
    assert_equal(muscaria_record.author, name.author,
                 "A blank author should still be filled")
  end

  def test_existing_genus_classification_gets_missing_names
    stub_if_amanita_muscaria
    genus = names(:amanita)
    genus.update_column(:classification,
                        "Kingdom: _Fungi_\r\nSuborder: _Zzyxineae_")
    name = create_name("Amanita muscaria")

    complete(name)

    assert(Name.exists?(text_name: "Zzyxineae", rank: "Suborder"),
           "A rank in the genus's classification should get a Name")
  end

  def test_existing_genus_classification_is_kept
    stub_if_amanita_muscaria
    genus = names(:amanita)
    old = "Domain: _Eukarya_\r\nKingdom: _Fungi_"
    genus.update!(classification: old)
    name = create_name("Amanita muscaria")

    complete(name)

    assert_equal(old, genus.reload.classification,
                 "An existing genus classification should not be replaced")
  end

  def test_complete_name_is_unchanged
    stub_if_name_by_key(161_267, "name_by_key_amanita_muscaria")
    record = muscaria_record
    names(:amanita).update_column(:classification, "Kingdom: _Fungi_")
    name = create_name("Amanita muscaria")
    name.update_columns(icn_id: record.record_number, author: record.author,
                        citation: record.citation, classification: "")

    assert_equal(:unchanged, complete(name).outcome,
                 "A Name with nothing left to fill should be unchanged")
  end

  def test_genus_picks_the_current_homonym
    stub_if_name_search("Amanita", "name_search_amanita")
    stub_if_name_by_key(17_045, "name_by_key_amanita")
    genus = names(:amanita)

    result = complete(genus)
    genus.reload

    assert_equal(:filled, result.outcome, "Expected the genus to be filled")
    assert_equal(17_045, genus.icn_id,
                 "Of three homonyms, IF's current one should be chosen")
    assert_equal("Pers.", genus.author, "Wrong author")
    assert_match(/Family: _Amanitaceae_\z/, genus.classification,
                 "The genus should be classified down to its family")
  end

  # IF lists a typification record beside the genus's record.
  def test_typification_record_is_set_aside
    stub_if_name_search("Melanopus", "name_search_melanopus")
    stub_if_name_by_key(18_036, "name_by_key_melanopus")
    genus = create_name("Melanopus")

    result = complete(genus)

    assert_equal(:filled, result.outcome,
                 "The typification should not make the genus ambiguous")
    assert_equal(18_036, genus.reload.icn_id,
                 "The genus's record, not its typification, should be used")
    assert_equal("Pat.", genus.author, "Wrong author")
  end

  # IF has three invalid Mucilago records beside the legitimate one.
  def test_sole_legitimate_record_is_used
    stub_if_name_search("Mucilago", "name_search_mucilago")
    stub_if_name_by_key(848_134, "name_by_key_mucilago")
    genus = create_name("Mucilago")

    result = complete(genus)

    assert_equal(:filled, result.outcome,
                 "Invalid homonyms should not make the genus ambiguous")
    assert_equal(848_134, genus.reload.icn_id,
                 "The legitimate record should be used")
    assert_equal("P. Micheli ex F.H. Wigg.", genus.author, "Wrong author")
  end

  # IF numbers this typification among infrageneric names; the job
  # matches by author, which the typification shares.
  def test_flagged_typification_is_set_aside
    stub_if_name_search("Grifola", "name_search_grifola")
    stub_if_name_by_key(17_697, "name_by_key_grifola")
    genus = create_name("Grifola Gray")

    result = complete(genus)

    assert_equal(:filled, result.outcome,
                 "The typification should not make the genus ambiguous")
    assert_equal(17_697, genus.reload.icn_id,
                 "The genus's record, not its typification, should be used")
  end

  # Both Leotia Pers. records are Legitimate; the later one is an isonym.
  def test_isonym_is_set_aside
    stub_if_name_search("Leotia", "name_search_leotia")
    stub_if_name_by_key(2737, "name_by_key_leotia")
    genus = create_name("Leotia Pers.")

    result = complete(genus)

    assert_equal(:filled, result.outcome,
                 "The isonym should not make the genus ambiguous")
    assert_equal(2737, genus.reload.icn_id,
                 "The original record, not its isonym, should be used")
  end

  def test_deprecated_genus_is_ambiguous
    stub_if_name_search("Amanita", "name_search_amanita")
    genus = names(:amanita)
    genus.update!(deprecated: true)

    result = complete(genus)

    assert_equal(:ambiguous, result.outcome,
                 "A deprecated Name may be any of the homonyms")
    assert_equal([17_043, 17_044, 17_045],
                 result.candidates.map(&:record_number),
                 "Every homonym should be offered")
    assert_nil(genus.reload.icn_id, "Nothing should be filled")
  end

  # NameByKey answering with nothing leaves the search record to fill from.
  def test_author_chooses_among_homonyms
    stub_if_name_search("Amanita", "name_search_amanita")
    stub_if_name_by_key(17_043, "name_search_none")
    genus = names(:amanita)
    genus.change_author("Dill. ex Boehm.")
    genus.save!

    complete(genus)

    assert_equal(17_043, genus.reload.icn_id,
                 "The homonym with the Name's author should be chosen")
  end

  def test_unmatched_author_is_ambiguous
    stub_if_name_search("Amanita", "name_search_amanita")
    genus = names(:amanita)
    genus.change_author("Nobody")
    genus.save!

    result = complete(genus)

    assert_equal(:ambiguous, result.outcome,
                 "No homonym has the Name's author")
    assert_match("Nobody", result.note, "The note should name the author")
  end

  def test_orthographic_variant_is_not_a_match
    xml = index_fungorum_xml("name_search_amanita_muscaria").
          sub("<NAME_x0020_STATUS>Legitimate",
              "<NAME_x0020_STATUS>Orthographic variant")
    stub_request(:get, "#{IF_BASE_URL}/NameSearch").
      with(query: hash_including("SearchText" => "Amanita muscaria")).
      to_return(status: 200, body: xml)
    name = create_name("Amanita muscaria")

    assert_equal(:not_found, complete(name).outcome,
                 "An orthographic variant should not be filled from")
  end

  def test_not_found
    stub_if_name_search("Amanita muscaria", "name_search_none")
    name = create_name("Amanita muscaria")

    assert_equal(:not_found, complete(name).outcome,
                 "An empty search should find nothing")
  end

  def test_icn_id_on_another_name_is_ambiguous
    stub_if_amanita_muscaria
    other = names(:amanita_boudieri)
    other.update!(icn_id: muscaria_record.record_number)
    name = create_name("Amanita muscaria")

    result = complete(name)

    assert_equal(:ambiguous, result.outcome,
                 "An IF number already on another Name needs a person")
    assert_match("Name ##{other.id}", result.note,
                 "The note should name the other Name")
    assert_nil(name.reload.icn_id, "Nothing should be filled")
  end

  def test_known_icn_id_skips_the_search
    stub_if_name_by_key(161_267, "name_by_key_amanita_muscaria")
    name = create_name("Amanita muscaria")
    name.update!(icn_id: 161_267)

    complete(name)

    assert_not_requested(:get, %r{/NameSearch})
    assert_equal(muscaria_record.author, name.reload.author,
                 "The author should come from the known record")
  end

  # MO writes "subg."; IF writes "subgen.".
  def test_subgenus_matches_index_fungorum_spelling
    stub_if_name_search("Rhizopogon subgen. Villosuli",
                        "name_search_rhizopogon_subgen_villosuli")
    stub_if_name_by_key(700_859, "name_by_key_rhizopogon_subgen_villosuli")
    name = create_name("Rhizopogon subg. Villosuli")
    assert_equal("Subgenus", name.rank, "Fixture should parse as a subgenus")

    result = complete(name)
    name.reload

    assert_equal(:filled, result.outcome, "The subgenus should be filled")
    assert_equal(700_859, name.icn_id, "Wrong icn_id")
    assert_equal("(A.H. Sm.) Grubisha & Trappe", name.author,
                 "Wrong author")
  end

  def test_icn_id_of_another_name_is_not_found
    stub_if_name_by_key(161_267, "name_by_key_amanita_muscaria")
    name = names(:amanita_boudieri)
    name.update!(icn_id: 161_267)

    assert_equal(:not_found, complete(name).outcome,
                 "A record for a different name should not be filled from")
    assert_not_requested(:get, %r{/NameSearch})
  end

  def test_unsavable_value_fails
    xml = index_fungorum_xml("name_by_key_amanita_muscaria").
          sub("<AUTHORS>(L.) Lam.", "<AUTHORS>(L.) Lam. 1783")
    stub_if_name_search("Amanita muscaria", "name_search_amanita_muscaria")
    stub_request(:get, "#{IF_BASE_URL}/NameByKey").
      with(query: { "NameKey" => "161267" }).
      to_return(status: 200, body: xml)
    name = create_name("Amanita muscaria")

    result = complete(name)

    assert_equal(:failed, result.outcome,
                 "An author MO rejects should fail the save")
    assert_not_nil(result.note, "The note should give the errors")
    assert(name.reload.author.blank?, "Nothing should be saved")
  end

  def test_unreadable_response_raises
    stub_request(:get, "#{IF_BASE_URL}/NameSearch").
      with(query: hash_including({})).
      to_return(status: 200, body: "<html>Service Unavailable")
    name = create_name("Amanita muscaria")

    assert_raises(IndexFungorum::Error,
                  "A response that is not XML should raise") do
      complete(name)
    end
  end

  def test_skips_names_if_cannot_hold
    sensu = names(:amanita_baccata_arora)
    provisional = create_name("Amanita sp. 'NY01'")

    [sensu, provisional].each do |name|
      assert_equal(:skipped, complete(name).outcome,
                   "#{name.search_name} should be skipped")
    end
  end

  def test_service_error_raises
    stub_request(:get, "#{IF_BASE_URL}/NameSearch").
      with(query: hash_including({})).to_return(status: 500)
    name = create_name("Amanita muscaria")

    assert_raises(IndexFungorum::Error,
                  "A failed request should raise IndexFungorum::Error") do
      complete(name)
    end
  end
end
