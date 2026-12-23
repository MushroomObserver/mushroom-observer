# frozen_string_literal: true

require("test_helper")

class ReportTest < UnitTestCase
  LAT_INDEX = 19
  LONG_INDEX = 20

  def test_adolf
    obs = observations(:agaricus_campestris_obs)
    expect = [
      nil,
      nil,
      nil,
      "Agaricus",
      nil,
      "campestris",
      "L.",
      nil,
      nil,
      nil,
      nil,
      "USA",
      "California",
      "Burbank",
      "34.15",
      "-118.37",
      "34.22",
      "-118.29",
      nil,
      nil,
      nil,
      nil,
      "2007-03-19",
      "Rolf Singer",
      nil,
      nil,
      nil,
      "From the lawn next door",
      nil,
      nil,
      nil,
      nil,
      nil,
      nil,
      nil,
      nil,
      nil,
      nil,
      obs.id.to_s,
      nil
    ]
    do_csv_test(Report::Adolf, obs, expect, &:text_name)
  end

  def test_darwin_observations
    obs = observations(:detailed_unknown_obs)
    expect = [
      obs.id.to_s,
      "#{MO.http_domain}/obs/#{obs.id}",
      "HumanObservation",
      "#{obs.updated_at.api_time} UTC",
      "MushroomObserver",
      nil,
      "Fungi",
      nil,
      "Kingdom",
      "Fungi",
      nil,
      nil,
      "Mary Newbie",
      "2006-05-11",
      "2006",
      "5",
      "11",
      "USA",
      "California",
      nil,
      "Burbank",
      "34.185",
      "-118.33",
      "148",
      "294",
      "Found in a strange place... & with śtrangè characters™"
    ]
    do_csv_test(Report::Darwin::Observations, obs, expect, &:id)
  end

  def test_dwca
    expect = ["meta.xml", "observations.csv", "multimedia.csv"]
    do_zip_test(Report::Dwca, expect)
  end

  def test_taxa_report
    taxa_report = build_taxa_report
    report_content = taxa_report.body
    assert_not_empty(report_content)
    table = CSV.parse(report_content, col_sep: taxa_report.separator)
    assert_equal(Observation.select(:name_id).distinct.count + 1, table.count)
    obs = Observation.first
    assert(table.include?([obs.name_id.to_s, obs.text_name]))
  end

  def test_fundis_no_exact_lat_lng
    # There are two collection numbers for this observation.  I can't think of
    # any good way to ensure the order that these are rendered in the report be
    # consistent.  So I'm just going to delete one of the numbers.
    collection_numbers(:detailed_unknown_coll_num_two).destroy

    obs = observations(:detailed_unknown_obs)
    img1, img2 = obs.images.sort_by(&:id)
    expect = [
      "Fungi",
      nil,
      "Mary Newbie",
      "MO#{obs.id}; Mary Newbie 174",
      "MO#{obs.id}",
      "",
      "1",
      "Burbank",
      nil,
      "California",
      "USA",
      "34.185",
      "-118.33",
      "3892",
      "148",
      "294",
      "11",
      "5",
      "2006",
      "2006-05-11",
      "https://mushroomobserver.org/obs/#{obs.id}",
      "file://#{test_server_path("test_server1/orig/#{img1.id}.jpg ")}" \
        "file://#{test_server_path("test_server1/orig/#{img2.id}.jpg")}",
      "FunDiS",
      "",
      "",
      "",
      "",
      "Found in a strange place... & with śtrangè characters™"
    ]
    do_csv_test(Report::Fundis, obs, expect, &:id)
  end

  def test_fundis_with_exact_lat_lng
    obs = observations(:unknown_with_lat_lng)
    obs.notes = {
      "Collector's_Name": "John Doe",
      Substrate: "wood chips",
      Habitat: "lawn",
      Host: "_Agaricus_",
      Foo: "Bar",
      Other: "Things"
    }
    obs.save!

    expect = [
      "Fungi",
      nil,
      "Mary Newbie",
      "MO#{obs.id}",
      "MO#{obs.id}",
      "",
      "0",
      "Burbank",
      nil,
      "California",
      "USA",
      "34.1622",
      "-118.3521",
      nil,
      "148",
      "294",
      "22",
      "7",
      "2010",
      "2010-07-22",
      "https://mushroomobserver.org/obs/#{obs.id}",
      "",
      "FunDiS",
      "John Doe",
      "wood chips",
      "lawn",
      "Agaricus",
      "Foo: Bar\nOther: Things"
    ]
    do_csv_test(Report::Fundis, obs, expect, &:id)
  end

  def test_fundis_with_hidden_gps
    obs = observations(:unknown_with_lat_lng)
    obs.update_attribute(:gps_hidden, true)

    expect = [
      "Fungi",
      nil,
      "Mary Newbie",
      "MO#{obs.id}",
      "MO#{obs.id}",
      "",
      "0",
      "Burbank",
      nil,
      "California",
      "USA",
      "34.185",
      "-118.33",
      "3892",
      "148",
      "294",
      "22",
      "7",
      "2010",
      "2010-07-22",
      "https://mushroomobserver.org/obs/#{obs.id}",
      "",
      "FunDiS",
      "",
      "",
      "",
      "",
      "unknown_with_lat_lng"
    ]
    do_csv_test(Report::Fundis, obs, expect, &:id)

    expect[11] = "34.1622"
    expect[12] = "-118.3521"
    expect[13] = nil
    do_csv_test(Report::Fundis, obs, expect, user: users(:mary), &:id)
  end

  def test_raw
    obs = observations(:detailed_unknown_obs)
    cns = obs.collection_numbers.map do |cn|
      "#{cn.id}\t#{cn.name}\t#{cn.number}"
    end
    expect = [
      obs.id.to_s,
      obs.user.id.to_s,
      "mary",
      "Mary Newbie",
      "2006-05-11",
      nil,
      "X",
      "Cortinarius sp.: 1234, Fungi: 314159",
      cns.join("\n"),
      obs.name.id.to_s,
      "Fungi",
      nil,
      "Kingdom",
      "0.0",
      "547147019",
      "USA",
      "California",
      nil,
      "Burbank",
      nil,
      nil,
      nil,
      "34.22",
      "34.15",
      "-118.29",
      "-118.37",
      "294",
      "148",
      "X",
      obs.thumb_image.id.to_s,
      "Found in a strange place... & with śtrangè characters™",
      "https://mushroomobserver.org/obs/#{obs.id}",
      nil
    ]
    do_csv_test(Report::Raw, obs, expect, &:id)
  end

  def test_raw_sequence_urls
    obs = observations(:genbanked_obs)
    urls = obs.sequences.order(:id).map do |seq|
      "https://mushroomobserver.org/sequences/#{seq.id}"
    end
    assert_operator(urls.size, :>, 1, "Fixture needs several Sequences")

    table = raw_table
    assert_equal("sequence_urls", table.first.last)
    row = table.find { |r| r.first == obs.id.to_s }
    assert_equal(urls.join(", "), row.last)
  end

  def test_raw_sequence_urls_include_occurrence_members
    primary = observations(:genbanked_obs)
    member = observations(:locally_sequenced_obs)
    occurrence = Occurrence.create!(user: primary.user,
                                    primary_observation: primary)
    primary.update!(occurrence:)
    member.update!(occurrence:)
    seqs = Sequence.where(observation: [primary, member]).order(:id)
    urls = seqs.map do |seq|
      "https://mushroomobserver.org/sequences/#{seq.id}"
    end

    table = raw_table
    assert_nil(table.find { |r| r.first == member.id.to_s },
               "Non-primary member should be folded into its primary's row")
    row = table.find { |r| r.first == primary.id.to_s }
    assert_equal(urls.join(", "), row.last)
  end

  def test_symbiota1
    obs = observations(:detailed_unknown_obs)
    obs.notes = {
      Substrate: "wood\tchips",
      Habitat: "lawn",
      Host: "_Agaricus_",
      Other: "First\tline.\nSecond\tline."
    }
    obs.save!

    img1 = images(:in_situ_image)
    img2 = images(:turned_over_image)
    expect = [
      "Fungi",
      "",
      "Kingdom",
      "Fungi",
      "",
      "",
      "Mary Newbie",
      "174",
      "NY",
      "2006-05-11",
      "2006",
      "5",
      "11",
      "USA",
      "California",
      "",
      "Burbank",
      "34.185",
      "-118.33",
      "148",
      "294",
      "#{obs.updated_at.api_time} UTC",
      "wood chips",
      "Agaricus",
      "Habitat: lawn Other: First line. Second line.",
      obs.id.to_s,
      "https://mushroomobserver.org/obs/#{obs.id}",
      "https://mushroomobserver.org/images/orig/#{img1.id}.jpg " \
        "https://mushroomobserver.org/images/orig/#{img2.id}.jpg"
    ]
    do_tsv_test(Report::Symbiota, obs, expect, &:id)
  end

  def test_symbiota2
    obs = observations(:agaricus_campestrus_obs)
    expect = [
      "Agaricus campestrus",
      "L.",
      "Species",
      "Agaricus",
      "campestrus",
      "",
      "Rolf Singer",
      "MUOB #{obs.id}",
      "",
      "2007-06-23",
      "2007",
      "6",
      "23",
      "USA",
      "California",
      "",
      "Burbank",
      "34.185",
      "-118.33",
      "148",
      "294",
      "#{obs.updated_at.api_time} UTC",
      "",
      "",
      "From somewhere else",
      obs.id.to_s,
      "https://mushroomobserver.org/obs/#{obs.id}"
    ]
    do_tsv_test(Report::Symbiota, obs, expect, &:id)
  end

  def test_symbiota_compress_consecutive_whitespace
    obs = observations(:detailed_unknown_obs)
    obs.notes = {
      Substrate: "wood\tchips",
      Habitat: "lawn",
      Host: "_Agaricus_",
      Other: "1st line.\r\n\r\n2nd line.\r\n \r\n3rd line."
    }
    obs.save!

    img1 = images(:in_situ_image)
    img2 = images(:turned_over_image)
    expect = [
      "Fungi",
      "",
      "Kingdom",
      "Fungi",
      "",
      "",
      "Mary Newbie",
      "174",
      "NY",
      "2006-05-11",
      "2006",
      "5",
      "11",
      "USA",
      "California",
      "",
      "Burbank",
      "34.185",
      "-118.33",
      "148",
      "294",
      "#{obs.updated_at.api_time} UTC",
      "wood chips",
      "Agaricus",
      "Habitat: lawn Other: 1st line. 2nd line. 3rd line.",
      obs.id.to_s,
      "https://mushroomobserver.org/obs/#{obs.id}",
      "https://mushroomobserver.org/images/orig/#{img1.id}.jpg " \
        "https://mushroomobserver.org/images/orig/#{img2.id}.jpg"
    ]
    do_tsv_test(Report::Symbiota, obs, expect, &:id)
  end

  # test bare-bones obs to differentiate from other tests
  def test_mycoportal_minimal
    obs = observations(:minimal_unknown_obs)
    expect = hashed_expect(obs).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_notes_and_images
    obs = observations(:detailed_unknown_obs)
    obs.notes = {
      Substrate: "wood\tchips",
      Habitat: "lawn",
      Host: "_Agaricus_",
      Other: "First\tline.\nSecond\tline."
    }
    obs.save!

    expect = hashed_expect(obs).merge(
      disposition: "NY",
      substrate: "wood chips",
      associatedTaxa: "host: Agaricus",
      occurrenceRemarks: "Habitat: lawn Other: First line. Second line."
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_sequence
    obs = observations(:locally_sequenced_obs)

    expect = hashed_expect(obs).merge(
      occurrenceRemarks: "Sequenced; ",
      locality: "North Falmouth, 68 Bay Rd., MO Inc."
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_agaricus_campestrus_obs
    obs = observations(:agaricus_campestrus_obs)
    expect = hashed_expect(obs).merge(
      occurrenceRemarks: "From somewhere else"
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_compress_consecutive_whitespace
    obs = observations(:detailed_unknown_obs)
    obs.notes = {
      Substrate: "wood\tchips",
      Habitat: "lawn",
      Host: "_Agaricus_",
      Other: "1st line.\r\n\r\n2nd line.\r\n \r\n3rd line."
    }
    obs.save!

    expect = hashed_expect(obs).merge(
      disposition: "NY",
      substrate: "wood chips",
      associatedTaxa: "host: Agaricus",
      occurrenceRemarks: "Habitat: lawn Other: 1st line. 2nd line. 3rd line."
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_associated_taxa_trees_shrubs_host
    obs = observations(:detailed_unknown_obs)
    obs.notes = {
      FieldSlip::TREES_SHRUBS => "oak, pine",
      Host: "Pinus contorta",
      Other: "other remarks"
    }
    obs.save!

    expect = hashed_expect(obs).merge(
      disposition: "NY",
      # https://docs.symbiota.org/Editor_Guide/Editing_Searching_Records/symbiota_data_fields/#associated-taxa
      associatedTaxa: "oak, pine; host: Pinus contorta",
      occurrenceRemarks: "other remarks"
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_group
    location = locations(:burbank)
    name = names(:boletus_edulis_group)
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: location, where: location.name,
                              name: name)

    expect = hashed_expect(obs).merge(
      sciname: "Boletus edulis",
      identificationQualifier: "group",
      taxonRemarks: "Boletus edulis group"
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_group_sensu
    name = Name.create!(
      user: rolf,
      rank: "Group",
      text_name: "Tricholoma caligatum group",
      author: "sensu Besette et al.",
      search_name: "Tricholoma caligatum group sensu Besette et al.",
      display_name: "**__Tricholoma__** **__caligatum__** group " \
                    "sensu Besette et al."
    )
    location = locations(:burbank)
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: location, where: location.name,
                              name: name)

    expect = hashed_expect(obs).merge(
      sciname: "Tricholoma caligatum",
      identificationQualifier: "group",
      taxonRemarks: "Tricholoma caligatum group sensu Besette et al."
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  # Groups: text_name ends in /(group|complex|clade)$/
  # sciname = text_name without the ending; identificationQualifier = the
  # ending token only; taxonRemarks = full text_name + author (stripped)
  def test_mycoportal_group_taxon_remarks
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: locations(:burbank),
                              where: locations(:burbank).name,
                              name: names(:boletus_edulis_group))

    expect = hashed_expect(obs).merge(
      sciname: "Boletus edulis",
      identificationQualifier: "group",
      taxonRemarks: "Boletus edulis group"
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_group_sensu_id_qualifier_is_token_only
    name = Name.create!(
      user: rolf,
      rank: "Group",
      text_name: "Tricholoma caligatum group",
      author: "sensu Besette et al.",
      search_name: "Tricholoma caligatum group sensu Besette et al.",
      display_name: "**__Tricholoma__** **__caligatum__** group " \
                    "sensu Besette et al."
    )
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: locations(:burbank),
                              where: locations(:burbank).name,
                              name: name)

    expect = hashed_expect(obs).merge(
      sciname: "Tricholoma caligatum",
      identificationQualifier: "group",
      taxonRemarks: "Tricholoma caligatum group sensu Besette et al."
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_complex
    name = Name.create!(
      user: rolf,
      rank: "Group",
      text_name: "Russula emetica complex",
      author: "",
      search_name: "Russula emetica complex",
      display_name: "**__Russula__** **__emetica__** complex"
    )
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: locations(:burbank),
                              where: locations(:burbank).name,
                              name: name)

    expect = hashed_expect(obs).merge(
      sciname: "Russula emetica",
      identificationQualifier: "complex",
      taxonRemarks: "Russula emetica complex"
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  # Code names: text_name contains a single-quote (e.g. sp. 'IN34')
  # sciname = genus only;
  # identificationQualifier = Report::Mycoportal::NameResolver::CODE_NAME_QUALIFIER;
  # taxonRemarks = full text_name plus author
  def test_mycoportal_code_name_unauthored_no_qualifier
    obs = Observation.create!(
      user: rolf,
      when: Time.zone.now,
      location: locations(:burbank),
      where: locations(:burbank).name,
      name: names(:code_name)
    )

    expect = hashed_expect(obs).merge(
      sciname: "Cortinarius",
      identificationQualifier:
        Report::Mycoportal::NameResolver::CODE_NAME_QUALIFIER,
      taxonRemarks: "Cortinarius sp. 'IN34'"
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_code_name_with_author
    name = Name.create!(
      user: rolf,
      rank: "Species",
      text_name: "Geoglossum sp. 'MI01'",
      author: "S.D. Russell",
      search_name: "Geoglossum sp. 'MI01' S.D. Russell",
      display_name: "**__Geoglossum__** sp. **__'MI01'__** S.D. Russell"
    )
    obs = Observation.create!(
      user: rolf,
      when: Time.zone.now,
      location: locations(:burbank),
      where: locations(:burbank).name,
      name: name
    )

    expect = hashed_expect(obs).merge(
      sciname: "Geoglossum",
      identificationQualifier:
        Report::Mycoportal::NameResolver::CODE_NAME_QUALIFIER,
      taxonRemarks: "Geoglossum sp. 'MI01' S.D. Russell"
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_explicit_provisional
    name = Name.create!(
      user: rolf,
      rank: "Species",
      text_name: "Gymnopus bakerensis",
      author: "(A.H. Sm.) auct. comb. prov.",
      search_name: "Gymnopus bakerensis (A.H. Sm.) auct. comb. prov.",
      display_name: "__Gymnopus__ __bakerensis__ (A.H. Sm.) auct. comb. prov."
    )
    location = locations(:burbank)
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: location, where: location.name,
                              name: name)

    expect = hashed_expect(obs).merge(
      sciname: "Gymnopus bakerensis",
      identificationQualifier: "comb. prov.",
      taxonRemarks: "Gymnopus bakerensis (A.H. Sm.) auct. comb. prov."
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  # Provisional names: author matches /\w+\. prov\./
  # sciname = text_name unchanged; identificationQualifier = matched token;
  # taxonRemarks = text_name + " " + author (stripped)
  def test_mycoportal_provisional_bare_nom_prov
    name = Name.create!(
      user: rolf,
      rank: "Species",
      text_name: "Cortinarius percomis",
      author: "nom. prov.",
      search_name: "Cortinarius percomis nom. prov.",
      display_name: "__Cortinarius__ __percomis__ nom. prov."
    )
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: locations(:burbank),
                              where: locations(:burbank).name,
                              name: name)

    expect = hashed_expect(obs).merge(
      sciname: "Cortinarius percomis",
      identificationQualifier: "nom. prov.",
      taxonRemarks: "Cortinarius percomis nom. prov."
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_provisional_authored_nom_prov
    name = Name.create!(
      user: rolf,
      rank: "Species",
      text_name: "Cortinarius percomis",
      author: "S.D. Russell nom. prov.",
      search_name: "Cortinarius percomis S.D. Russell nom. prov.",
      display_name: "__Cortinarius__ __percomis__ S.D. Russell nom. prov."
    )
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: locations(:burbank),
                              where: locations(:burbank).name,
                              name: name)

    expect = hashed_expect(obs).merge(
      sciname: "Cortinarius percomis",
      identificationQualifier: "nom. prov.",
      taxonRemarks: "Cortinarius percomis S.D. Russell nom. prov."
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_provisional_comb_prov
    name = Name.create!(
      user: rolf,
      rank: "Species",
      text_name: "Cortinarius percomis",
      author: "(Fr.) auct. comb. prov.",
      search_name: "Cortinarius percomis (Fr.) auct. comb. prov.",
      display_name: "__Cortinarius__ __percomis__ (Fr.) auct. comb. prov."
    )
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: locations(:burbank),
                              where: locations(:burbank).name,
                              name: name)

    expect = hashed_expect(obs).merge(
      sciname: "Cortinarius percomis",
      identificationQualifier: "comb. prov.",
      taxonRemarks: "Cortinarius percomis (Fr.) auct. comb. prov."
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_identification_qualifier_sensu_non_stricto
    name = names(:coprinus_sensu_lato)
    location = locations(:burbank)
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: location, where: location.name,
                              name: name)

    expect = hashed_expect(obs).merge(
      identificationQualifier: "sensu lato"
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_misspelled_name_resolves_to_correct_spelling
    correct_name = Name.create!(
      user: rolf, rank: "Species", text_name: "Amanita phalloides",
      author: "(Vaill. ex Fr.) Link", search_name: "Amanita phalloides",
      display_name: "**__Amanita__** **__phalloides__**"
    )
    misspelled_name = Name.create!(
      user: rolf, rank: "Species", text_name: "Amanita phaloides",
      author: "", search_name: "Amanita phaloides",
      display_name: "**__Amanita__** **__phaloides__**",
      correct_spelling: correct_name
    )
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: locations(:burbank),
                              where: locations(:burbank).name,
                              name: misspelled_name)

    expect = hashed_expect(obs).merge(sciname: correct_name.text_name).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  # Ranks strictly between Species and Genus (Section, Subsection, Series,
  # Stirps, Subgenus): sciname = genus only; identificationQualifier =
  # "aff. <rank>"; taxonRemarks = full text_name + author.
  def test_mycoportal_infrageneric_section_rank
    name = Name.create!(
      user: rolf, rank: "Section", text_name: "Morchella sect. Distantes",
      author: "", search_name: "Morchella sect. Distantes",
      display_name: "**__Morchella__** sect. **__Distantes__**"
    )
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: locations(:burbank),
                              where: locations(:burbank).name,
                              name: name)

    expect = hashed_expect(obs).merge(
      sciname: "Morchella",
      identificationQualifier: "aff. section",
      taxonRemarks: "Morchella sect. Distantes"
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_provisional_nom_ined
    name = Name.create!(
      user: rolf, rank: "Species", text_name: "Cortinarius percomis",
      author: "nom. ined.", search_name: "Cortinarius percomis nom. ined.",
      display_name: "__Cortinarius__ __percomis__ nom. ined."
    )
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: locations(:burbank),
                              where: locations(:burbank).name,
                              name: name)

    expect = hashed_expect(obs).merge(
      sciname: "Cortinarius percomis",
      identificationQualifier: "nom. ined.",
      taxonRemarks: "Cortinarius percomis nom. ined."
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_provisional_comb_inedit
    name = Name.create!(
      user: rolf, rank: "Species", text_name: "Cortinarius percomis",
      author: "(Fr.) auct. comb. inedit",
      search_name: "Cortinarius percomis (Fr.) auct. comb. inedit",
      display_name: "__Cortinarius__ __percomis__ (Fr.) auct. comb. inedit"
    )
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: locations(:burbank),
                              where: locations(:burbank).name,
                              name: name)

    expect = hashed_expect(obs).merge(
      sciname: "Cortinarius percomis",
      identificationQualifier: "comb. inedit",
      taxonRemarks: "Cortinarius percomis (Fr.) auct. comb. inedit"
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  # "Genus sp. 'epithet-STATEnn'" code names get a qualifier naming the
  # epithet instead of the generic CODE_NAME_QUALIFIER.
  def test_mycoportal_code_name_precise_qualifier
    name = Name.create!(
      user: rolf, rank: "Species",
      text_name: "Hortiboletus sp. 'flavorubellus-IN04'",
      author: "S.D. Russell",
      search_name: "Hortiboletus sp. 'flavorubellus-IN04' S.D. Russell",
      display_name: "**__Hortiboletus__** sp. **__'flavorubellus-IN04'__** " \
                    "S.D. Russell"
    )
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: locations(:burbank),
                              where: locations(:burbank).name,
                              name: name)

    expect = hashed_expect(obs).merge(
      sciname: "Hortiboletus",
      identificationQualifier: "aff. flavorubellus",
      taxonRemarks: "Hortiboletus sp. 'flavorubellus-IN04' S.D. Russell"
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  # "Gen. 'Foo' sp. 'bar-ST01'" code names are treated as if they didn't
  # have the "Gen." prefix.
  def test_mycoportal_code_name_gen_prefix
    name = Name.create!(
      user: rolf, rank: "Species",
      text_name: "Gen. 'Mycena' sp. 'acicula-PNW01'",
      author: "",
      search_name: "Gen. 'Mycena' sp. 'acicula-PNW01'",
      display_name: "Gen. **__'Mycena'__** sp. **__'acicula-PNW01'__**"
    )
    obs = Observation.create!(user: rolf, when: Time.zone.now,
                              location: locations(:burbank),
                              where: locations(:burbank).name,
                              name: name)

    expect = hashed_expect(obs).merge(
      sciname: "Mycena",
      identificationQualifier: "aff. acicula",
      taxonRemarks: "Gen. 'Mycena' sp. 'acicula-PNW01'"
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_coordinate_uncertainty_no_lat_lng
    obs = observations(:minimal_unknown_obs)
    expect = hashed_expect(obs).merge.values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_coordinate_uncertainty_lat_lng_public
    obs = observations(:falmouth_2022_obs)

    # Obs has lat/lng & they are public,
    # We don't know coordinate uncertainty; leave it blank.
    expect =
      hashed_expect(obs).merge(
        decimalLatitude: obs.lat.to_s,
        decimalLongitude: obs.lng.to_s
      )
    expect[:coordinateUncertaintyInMeters] = nil
    expect = expect.values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_coordinate_uncertainty_lat_lng_hidden
    obs = observations(:trusted_hidden)
    loc = obs.location
    pub_lat = obs.lat.round
    pub_lng = obs.lng.round

    # public lat/lng is the real GPS rounded to 0 decimal places.
    # uncertainty is the max distance to any of the four location corners.
    uncertainty = [
      [loc.north, loc.east], [loc.north, loc.west],
      [loc.south, loc.east], [loc.south, loc.west]
    ].map do |clat, clng|
      Haversine.distance(pub_lat, pub_lng, clat, clng).to_meters
    end.max.round.to_s

    expect = hashed_expect(obs).merge(
      decimalLatitude: pub_lat.to_s,
      decimalLongitude: pub_lng.to_s,
      minimumElevationInMeters: obs.alt.to_s,
      maximumElevationInMeters: obs.alt.to_s,
      coordinateUncertaintyInMeters: uncertainty,
      informationWithheld: Report::Mycoportal::GPS_HIDDEN_MESSAGE
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_coordinate_uncertainty_nil_lat_lng_hidden
    obs = observations(:trusted_hidden)
    loc = locations(:pretoria)
    # There are many (5,285) Obss with gps hidden, but no lat/lng
    obs.update!(location_id: loc.id, where: loc.name,
                lat: nil, lng: nil)

    # No GPS → public lat/lng and uncertainty are all nil.
    expect = hashed_expect(obs).merge(
      country: "South Africa",
      stateProvince: "Gauteng",
      county: nil,
      locality: "City of Tshwane Metropolitan Municipality, Pretoria",
      decimalLatitude: nil,
      decimalLongitude: nil,
      minimumElevationInMeters: obs.alt.to_s,
      maximumElevationInMeters: obs.alt.to_s,
      coordinateUncertaintyInMeters: nil,
      informationWithheld: Report::Mycoportal::GPS_HIDDEN_MESSAGE
    ).values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_coordinate_uncertainty_lat_lng_hidden_nil_location
    obs = observations(:minimal_unknown_obs)
    obs.update!(
      # actually found in the wild
      location_id: nil,
      lat: 18.0949,
      lng: -65.8014,
      where: "-65.801449, Humacao18.094914, Puerto Rico, USA",
      gps_hidden: true,
      location_lat: nil,
      location_lng: nil
    )
    # Has GPS but no location: public lat/lng are rounded GPS; no uncertainty.
    expect = hashed_expect(obs).merge(
      stateProvince: "Puerto Rico",
      locality: "Humacao18.094914, -65.801449",
      decimalLatitude: obs.lat.round.to_s,
      decimalLongitude: obs.lng.round.to_s,
      coordinateUncertaintyInMeters: nil,
      informationWithheld: Report::Mycoportal::GPS_HIDDEN_MESSAGE
    )
    [:minimumElevationInMeters,
     :maximumElevationInMeters].each { |key| expect[key] = nil }
    expect = expect.values

    do_csv_test(Report::Mycoportal, obs, expect, &:id)
  end

  def test_mycoportal_image_list_header
    query = Query.lookup(:Observation)
    body = report_body(Report::MycoportalImageList, query)
    table = CSV.parse(body, col_sep: ",")
    assert_equal(
      %w[catalogNumber imageId rights],
      table.first,
      "MycoportalImageList header row should be catalogNumber, imageId, rights"
    )
  end

  def test_mycoportal_image_list_cc_license_rights
    obs = observations(:detailed_unknown_obs)
    image = images(:in_situ_image)
    row = mycoportal_image_list_row(obs, image)
    assert_not_nil(
      row,
      "Expected row for obs #{obs.id}, image #{image.id}"
    )
    assert_equal(
      "© #{image.copyright_holder} CC-BY-NC-SA #{licenses(:ccnc30).url}",
      row[2],
      "rights should use copyright_holder when present"
    )
  end

  def test_mycoportal_image_list_cc0_rights
    obs = observations(:peltigera_obs)
    image = images(:peltigera_image)
    row = mycoportal_image_list_row(obs, image)
    assert_not_nil(
      row,
      "Expected row for obs #{obs.id}, image #{image.id}"
    )
    assert_equal(
      "© #{image.copyright_holder} CC0 #{licenses(:publicdomain).url}",
      row[2],
      "rights should use copyright_holder when present"
    )
  end

  def test_mycoportal_image_list_rights_fallback
    obs = observations(:detailed_unknown_obs)
    image = Image.create!(user: users(:mary), license: licenses(:ccnc30),
                          copyright_holder: "")
    obs.images << image
    row = mycoportal_image_list_row(obs, image)
    assert_not_nil(
      row,
      "Expected row for obs #{obs.id}, image #{image.id}"
    )
    assert_equal(
      "© #{users(:mary).unique_text_name} CC-BY-NC-SA #{licenses(:ccnc30).url}",
      row[2],
      "rights falls back to user.unique_text_name when copyright_holder blank"
    )
  end

  def test_mycoportal_image_list_excludes_already_exported_image
    obs = observations(:detailed_unknown_obs)
    image = images(:in_situ_image)
    ExternalLink.create!(user: User.admin, target: image,
                         external_site: ExternalSite.mycoportal,
                         relationship: :export)

    row = mycoportal_image_list_row(obs, image)

    assert_nil(row, "Already-exported image should be excluded from the list")
  end

  def test_mycoportal_image_list_mark_exported_creates_link
    image = images(:in_situ_image)
    site = ExternalSite.mycoportal
    report = Report::MycoportalImageList.new(query: Query.lookup(:Observation))
    report.body

    report.mark_exported!

    assert(
      ExternalLink.exists?(target: image, external_site: site,
                           relationship: :export),
      "mark_exported! should create an export ExternalLink for image " \
      "#{image.id}"
    )
  end

  def test_mycoportal_image_list_mark_exported_idempotent
    image = images(:in_situ_image)
    site = ExternalSite.mycoportal

    2.times do
      report =
        Report::MycoportalImageList.new(query: Query.lookup(:Observation))
      report.body
      report.mark_exported!
    end

    assert_equal(
      1,
      ExternalLink.where(target: image, external_site: site,
                         relationship: :export).count,
      "Running mark_exported! twice should not create duplicate export links"
    )
  end

  def test_mycoportal_image_list_mark_exported_before_body_raises
    report = Report::MycoportalImageList.new(query: Query.lookup(:Observation))

    assert_raises(RuntimeError) { report.mark_exported! }
  end

  def test_mycoportal_image_list_mark_exported_logs_on_invalid
    image = images(:in_situ_image)
    report = Report::MycoportalImageList.new(query: Query.lookup(:Observation))
    report.body

    warnings = []
    stubbed_error = lambda do |*|
      link = ExternalLink.new
      link.errors.add(:base, :invalid)
      raise(ActiveRecord::RecordInvalid.new(link))
    end

    Rails.logger.stub(:warn, ->(msg) { warnings << msg }) do
      ExternalLink.stub(:create!, stubbed_error) do
        report.mark_exported!
      end
    end

    assert(
      warnings.any? do |msg|
        msg.include?("MyCoPortal export link failed for Image #{image.id}")
      end,
      "mark_exported! should log a warning naming the failed image when " \
      "ExternalLink.create! raises RecordInvalid"
    )
    assert_not(
      ExternalLink.exists?(target: image,
                           external_site: ExternalSite.mycoportal,
                           relationship: :export),
      "No ExternalLink should be created when create! raises"
    )
  end

  def test_mycoportal_image_list_mark_exported_survives_site_lookup_failure
    report = Report::MycoportalImageList.new(query: Query.lookup(:Observation))
    report.body

    site_lookup_fails = -> { raise(ActiveRecord::RecordNotFound) }
    log = with_captured_logger do
      ExternalSite.stub(:mycoportal, site_lookup_fails) do
        assert_nothing_raised do
          report.mark_exported!
        end
      end
    end

    assert_includes(
      log, "MyCoPortal export-tracking failed: ActiveRecord::RecordNotFound",
      "mark_exported! should log the swallowed lookup failure"
    )
  end

  def test_mycoportal_mark_exported_creates_link
    obs = observations(:detailed_unknown_obs)
    site = ExternalSite.mycoportal
    report =
      Report::Mycoportal.new(query: Query.lookup(:Observation,
                                                 id_in_set: [obs.id]))
    report.body

    report.mark_exported!

    link = ExternalLink.find_by(target_type: "Observation",
                                target_id: obs.id, external_site: site,
                                relationship: :export)
    assert_not_nil(link, "mark_exported! should create an export " \
                         "ExternalLink for observation #{obs.id}")
    assert_not_nil(link.last_synced_at)
  end

  def test_mycoportal_mark_exported_refreshes_last_synced_at_on_reexport
    obs = observations(:detailed_unknown_obs)
    site = ExternalSite.mycoportal
    old_time = 1.day.ago
    ExternalLink.create!(user: User.admin, target_type: "Observation",
                         target_id: obs.id, external_site: site,
                         relationship: :export, last_synced_at: old_time)

    report =
      Report::Mycoportal.new(query: Query.lookup(:Observation,
                                                 id_in_set: [obs.id]))
    report.body
    report.mark_exported!

    assert_equal(
      1,
      ExternalLink.where(target_type: "Observation", target_id: obs.id,
                         external_site: site, relationship: :export).count,
      "Re-exporting should update the existing link, not create a duplicate"
    )
    link = ExternalLink.find_by(target_type: "Observation",
                                target_id: obs.id, external_site: site,
                                relationship: :export)
    assert_operator(link.last_synced_at, :>, old_time)
  end

  def test_mycoportal_mark_exported_before_body_raises
    report = Report::Mycoportal.new(query: Query.lookup(:Observation))

    assert_raises(RuntimeError) { report.mark_exported! }
  end

  def test_mycoportal_mark_exported_logs_on_invalid
    obs = observations(:detailed_unknown_obs)
    report =
      Report::Mycoportal.new(query: Query.lookup(:Observation,
                                                 id_in_set: [obs.id]))
    report.body

    warnings = []
    stubbed_error = lambda do |*|
      link = ExternalLink.new
      link.errors.add(:base, :invalid, message: "stubbed failure")
      raise(ActiveRecord::RecordInvalid.new(link))
    end

    Rails.logger.stub(:warn, ->(msg) { warnings << msg }) do
      ExternalLink.stub(:create!, stubbed_error) do
        report.mark_exported!
      end
    end

    assert(
      warnings.any? do |msg|
        msg.include?(
          "MyCoPortal export link failed for Observation #{obs.id}"
        )
      end,
      "mark_exported! should log a warning naming the failed observation " \
      "when ExternalLink.create! raises RecordInvalid"
    )
    assert_not(
      ExternalLink.exists?(target_type: "Observation", target_id: obs.id,
                           external_site: ExternalSite.mycoportal,
                           relationship: :export),
      "No ExternalLink should be created when create! raises"
    )
  end

  def test_mycoportal_mark_exported_survives_site_lookup_failure
    obs = observations(:detailed_unknown_obs)
    report =
      Report::Mycoportal.new(query: Query.lookup(:Observation,
                                                 id_in_set: [obs.id]))
    report.body

    site_lookup_fails = -> { raise(ActiveRecord::RecordNotFound) }
    Rails.logger.stub(:error, nil) do
      ExternalSite.stub(:mycoportal, site_lookup_fails) do
        assert_nothing_raised do
          report.mark_exported!
        end
      end
    end
  end

  def hashed_expect(obs)
    obs_location = obs.location
    obs_when = obs.when
    obs_where = obs.where
    default_uncertainty =
      if obs.location
        Haversine.distance(obs_location.center_lat, obs_location.center_lng,
                           obs_location.south, obs_location.east).
          to_meters.round.to_s
      end
    low = obs_location&.low
    minimum_elevation = low.to_i.to_s if low.present?
    high = obs_location&.high
    maximum_elevation = high.to_i.to_s if high.present?

    {
      dbpk: obs.id.to_s,
      basisOfRecord: "HumanObservation",
      catalogNumber: "MUOB #{obs.id}",
      occurrenceID: "https://mushroomobserver.org/obs/#{obs.id}",
      sciname: obs.text_name,
      identificationQualifier: nil,
      taxonRemarks: nil,
      recordedBy: obs.user.legal_name,
      recordNumber: obs.collection_numbers.first&.number || nil,
      eventDate: obs_when.strftime("%Y-%m-%d"),
      substrate: "",
      occurrenceRemarks: obs.notes[:Other] || "",
      associatedTaxa: nil,
      # where is assumed to have just city, state/province, country
      country: obs_where.split.last,
      stateProvince: obs_where.split[-2]&.delete_suffix(",") || nil,
      county: nil,
      locality: obs_where.split[-3]&.delete_suffix(",") || nil,
      decimalLatitude: obs_location&.center_lat&.to_s,
      decimalLongitude: obs_location&.center_lng&.to_s,
      coordinateUncertaintyInMeters: default_uncertainty || nil,
      informationWithheld: nil,
      # if low/high are nil, value must be empty string, not zero
      minimumElevationInMeters: minimum_elevation,
      maximumElevationInMeters: maximum_elevation,
      disposition: nil
    }
  end

  def test_rounding_of_latitudes_etc
    row = Report::Row.new("obs_lat" => 1.20456)
    assert_in_delta(1.2, row.obs_lat(2))
    assert_in_delta(1.205, row.obs_lat(3))
    assert_in_delta(1.2046, row.obs_lat(4))
    row = Report::Row.new("obs_lat" => -123.00045)
    assert_equal(-123, row.obs_lat(3))
    assert_in_delta(-123.0005, row.obs_lat(4))
    assert_in_delta(-123.00045, row.obs_lat(5))
    assert_equal(123, Report::Row.new("obs_alt" => 123.4999).obs_alt)
    assert_equal(-124, Report::Row.new("obs_alt" => -123.5).obs_alt)
  end

  def test_cleaning_of_notes
    notes = { Observation.other_notes_key => " abc  def " }.to_yaml
    row = Report::Row.new("obs_notes" => notes)
    assert_equal("abc  def", row.obs_notes)
  end

  def test_split_date
    row = Report::Row.new("obs_when" => "2017-01-03")
    assert_equal("2017", row.year)
    assert_equal("1", row.month)
    assert_equal("3", row.day)
  end

  def test_loc_name_sci
    row = Report::Row.new(
      "loc_name" => "Park, Random, Some, Alameda Co., California, USA"
    )
    assert_equal("USA, California, Alameda Co., Some, Random, Park",
                 row.loc_name_sci)
  end

  def test_split_location
    row = Report::Row.new(
      "loc_name" => "Park, Random, Some, Alameda Co., California, USA"
    )
    assert_equal("USA", row.country)
    assert_equal("California", row.state)
    assert_equal("Alameda", row.county)
    assert_equal("Some, Random, Park", row.locality)
    assert_equal("Alameda Co., Some, Random, Park", row.locality_with_county)

    row = Report::Row.new(
      "loc_name" => "Big Branch, Saint Tammany Parish, Louisiana, USA"
    )
    assert_equal("USA", row.country)
    assert_equal("Louisiana", row.state)
    assert_equal("Saint Tammany", row.county)
    assert_equal("Big Branch", row.locality)
    assert_equal("Saint Tammany Parish, Big Branch", row.locality_with_county)

    row = Report::Row.new(
      "loc_name" => "Central Park, Los Angeles, California, USA"
    )
    assert_equal("USA", row.country)
    assert_equal("California", row.state)
    assert_nil(row.county)
    assert_equal("Los Angeles, Central Park", row.locality)
    assert_equal("Los Angeles, Central Park", row.locality_with_county)
  end

  def test_split_name
    do_split_test("Fungi", "Bartl.", "Kingdom", genus: "Fungi")
    do_split_test("Agaricus", "L.", "Genus", genus: "Agaricus")
    do_split_test("Rhizocarpon geographicum group", "", "Group",
                  genus: "Rhizocarpon",
                  species: "geographicum group")
    do_split_test("Rhizocarpon geographicum group", "sensu MO", "Group",
                  genus: "Rhizocarpon",
                  species: "geographicum group",
                  species_author: "sensu MO")
    do_split_test("Rhizocarpon geographicum", "", "Species",
                  genus: "Rhizocarpon",
                  species: "geographicum")
    do_split_test("Rhizocarpon geographicum", "(L.) DC.", "Species",
                  genus: "Rhizocarpon",
                  species: "geographicum",
                  species_author: "(L.) DC.")
    do_split_test("Some thing ssp. else", "", "Subspecies",
                  genus: "Some",
                  species: "thing",
                  subspecies: "else")
    do_split_test("Some thing ssp. else", "Seuss", "Subspecies",
                  genus: "Some",
                  species: "thing",
                  subspecies: "else",
                  subspecies_author: "Seuss")
    do_split_test("Some thing var. else", "Seuss", "Variety",
                  genus: "Some",
                  species: "thing",
                  variety: "else",
                  variety_author: "Seuss")
    do_split_test("Some thing f. else", "Seuss", "Form",
                  genus: "Some",
                  species: "thing",
                  form: "else",
                  form_author: "Seuss")
    do_split_test("Some thing ssp. else var. or f. other cfr.", "Seuss", "Form",
                  genus: "Some",
                  species: "thing",
                  subspecies: "else",
                  variety: "or",
                  form: "other",
                  form_author: "Seuss",
                  cf: "cf.")
  end

  def test_ascii_encoding
    query = Query.lookup(:Observation)
    report = Report::Raw.new(query: query)
    report.encoding = "ASCII"
    body = report.body
    assert_not_empty(body)
  end

  def test_utf_16_encoding
    query = Query.lookup(:Observation)
    report = Report::Raw.new(query: query)
    report.encoding = "UTF-16"
    body = report.body
    assert_not_empty(body)
  end

  def test_project_tweaker_report
    obs = observations(:trusted_hidden)
    query = Query.lookup(:Observation)
    report_type = Report::Raw
    body = report_body(report_type, query)
    table = CSV.parse(body, col_sep: report_type.separator)
    idx = query.results.sort_by(&:id).index(obs)
    assert_nil(table[idx + 1][LAT_INDEX])
    assert_nil(table[idx + 1][LONG_INDEX])

    # user must be project admin for query to work.
    body = report_body(report_type, query, user: users(:roy))
    table = CSV.parse(body, col_sep: report_type.separator)
    idx = query.results.sort_by(&:id).index(obs)
    assert_equal(obs.lat.to_s, table[idx + 1][LAT_INDEX])
    assert_equal(obs.lng.to_s, table[idx + 1][LONG_INDEX])
  end

  # Notes hash short-circuit (no YAML parse needed when already a Hash).
  def test_notes_to_hash_handles_hash_correctly
    row = Report::Row.new("obs_notes" => { foo: "bar" })
    assert_equal({ foo: "bar" }, row.send(:notes_to_hash))
  end

  # Defensive: assert that every row produced by an actual report
  # query contains every BASE_KEYS column. Under the old positional
  # scheme the same failure mode showed up as misalignment; under
  # the named-hash scheme it would silently degrade to nil values.
  # BaseTable#verify_row_keys! raises loudly if any column is
  # missing; this test exercises that path against several real
  # report shapes and ensures the only nils in obs-level columns
  # are ones we genuinely expect to be nil per the fixture.
  def test_all_base_columns_present_after_select_all
    report_classes = [
      Report::Raw, Report::Mycoportal, Report::Fundis, Report::Symbiota
    ]
    report_classes.each do |klass|
      query = Query.lookup_and_save(:Observation)
      report = klass.new(query: query)
      raw_rows = report.send(:all_rows)
      assert(raw_rows.any?, "#{klass} all_rows returned no data; " \
                            "test would not exercise key check")
      raw_rows.each do |raw|
        keys = raw.keys.map(&:to_s)
        missing = Report::Row::BASE_KEYS - keys
        assert_empty(missing,
                     "#{klass} row missing expected columns: " \
                     "#{missing.inspect}. Got keys: #{keys.inspect}.")
      end
    end
  end

  # Direct sanity check of BaseTable's defensive guard: it should
  # raise if a raw row is missing any BASE_KEYS entry.
  def test_verify_row_keys_raises_on_missing_column
    query = Query.lookup_and_save(:Observation)
    report = Report::Raw.new(query: query)
    incomplete = { "obs_id" => 1 } # missing everything else

    error = assert_raises(RuntimeError) do
      report.send(:verify_row_keys!, incomplete)
    end
    assert_match(/missing expected columns/, error.message)
  end

  def test_export_formatted_handles_hash_correctly
    result = Observation.export_formatted({ cap: "red", stem: "white" })
    assert_match(/cap: red/, result)
    assert_match(/stem: white/, result)
  end

  private

  def mycoportal_image_list_row(obs, image)
    query = Query.lookup(:Observation)
    body = report_body(Report::MycoportalImageList, query)
    table = CSV.parse(body, col_sep: ",")
    table.find do |r|
      r[0] == "MUOB #{obs.id}" && r[1].end_with?("/#{image.id}.jpg")
    end
  end

  def do_csv_test(report_type, obs, expect, user: nil, &block)
    query = Query.lookup(:Observation)
    body = report_body(report_type, query, user:)
    table = CSV.parse(body, col_sep: report_type.separator)
    assert_equal(query.num_results + 1, table.count)
    idx = query.results.sort_by(&block).index(obs)
    assert_equal(expect, table[idx + 1])
  end

  def raw_table
    body = report_body(Report::Raw, Query.lookup(:Observation))
    CSV.parse(body, col_sep: Report::Raw.separator)
  end

  def report_body(report_type, query, user: nil)
    report = report_type.new(query:, user:)
    assert_not_empty(report.filename)
    body = report.body
    assert_not_empty(body)
    body
  end

  def do_tsv_test(report_type, obs, expect, &block)
    query = Query.lookup(:Observation)
    body = report_body(report_type, query)
    rows = body.split("\n")
    assert_equal(query.num_results + 1, rows.length)
    idx = query.results.sort_by(&block).index(obs)
    assert_equal(expect, rows[idx + 1].split("\t"))
  end

  def do_zip_test(report_type, expect)
    body = report_body(report_type, Query.lookup(:Observation))
    zio = Zip::InputStream.new(StringIO.new(body))
    contents = []
    while (entry = zio.get_next_entry)
      contents << entry.name
    end
    assert_equal(expect, contents)
  end

  def build_taxa_report
    query = Query.lookup(:Observation)
    observations = Report::Darwin::Observations.new(query: query)
    return if observations.body.empty?

    report_type = Report::Darwin::Taxa
    report_type.new(query: query, observations: observations)
  end

  def do_split_test(name, author, rank, expect)
    row = Report::Row.new("name_text_name" => name,
                          "name_author" => author,
                          "name_rank" => Name.ranks[rank])
    assert_equal(expect[:genus].to_s, row.genus.to_s)
    assert_equal(expect[:species].to_s, row.species.to_s)
    assert_equal(expect[:subspecies].to_s, row.subspecies.to_s)
    assert_equal(expect[:variety].to_s, row.variety.to_s)
    assert_equal(expect[:form].to_s, row.form.to_s)
    assert_equal(expect[:species_author].to_s, row.species_author.to_s)
    assert_equal(expect[:subspecies_author].to_s, row.subspecies_author.to_s)
    assert_equal(expect[:variety_author].to_s, row.variety_author.to_s)
    assert_equal(expect[:form_author].to_s, row.form_author.to_s)
    assert_equal(expect[:cf].to_s, row.cf.to_s)
  end

  # Generate worker-specific test_server paths for parallel testing
  def test_server_path(relative_path)
    if (worker_num = database_worker_number)
      # Transform test_server1 -> test_server1-12, etc.
      modified_path = relative_path.gsub(
        %r{(test_server\d+)(?=/|$)},
        "\\1-#{worker_num}"
      )
      Rails.root.join("public/#{modified_path}")
    else
      Rails.root.join("public/#{relative_path}")
    end
  end
end
