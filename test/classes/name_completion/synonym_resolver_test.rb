# frozen_string_literal: true

require("test_helper")

class NameCompletion::SynonymResolverTest < UnitTestCase
  IFRecord = Struct.new(:record_number, :text_name, :author, :year,
                        :citation, keyword_init: true)
  MBRecord = Struct.new(:current_name_nr, :synonyms, :year, :bibliography,
                        keyword_init: true)

  # Answers NameByKey from a Hash.
  class FakeClient
    def initialize(records)
      @records = records
    end

    def name_by_key(number)
      @records[number]
    end
  end

  NEW_NR = 515_634
  OLD_NR = 320_122
  BIBLIOGRAPHY = "Aveskamp, M.M. et al. 2010. Highlights of the " \
                 "Didymellaceae. Studies in Mycology. 65:1-60"

  def create_name(str)
    name = Name.new_name(Name.parse_name(str).params.merge(user: rolf))
    name.skip_notify = true
    assert(name.save, "Could not create #{str}: #{name.dump_errors}")
    name
  end

  def new_record(year: "2010")
    IFRecord.new(record_number: NEW_NR, text_name: "Boeremia hedericola",
                 year:, citation: "Stud. Mycol. 65: 1 (2010)")
  end

  def old_record
    IFRecord.new(record_number: OLD_NR, text_name: "Phoma hedericola",
                 author: "(Durieu & Mont.) Boerema", year: "1976")
  end

  # MB lists every name linked to this one except itself.
  def resolve(name, current:, record: new_record)
    synonyms = { OLD_NR => nil, NEW_NR => nil }.except(record.record_number)
    mycobank = MBRecord.new(current_name_nr: current, synonyms:,
                            bibliography: BIBLIOGRAPHY)
    NameCompletion::SynonymResolver.new(
      name:, record:, mycobank:,
      client: FakeClient.new({ OLD_NR => old_record })
    ).resolve
  end

  def test_older_synonym_is_deprecated_with_a_comment
    old = create_name("Phoma hedericola")
    old.update!(icn_id: OLD_NR)
    added = create_name("Boeremia hedericola")

    assert_equal([old], resolve(added, current: NEW_NR),
                 "The older synonym should be deprecated")
    old.reload
    assert(old.deprecated, "The older synonym should be deprecated")
    assert_not(added.reload.deprecated, "The new Name should stay accepted")
    assert_equal(added.synonym_id, old.synonym_id,
                 "The two should share a synonym group")
    assert_equal(BIBLIOGRAPHY, Comment.where(target: old).last&.comment,
                 "The comment should be the new Name's protologue citation")
  end

  def test_synonym_found_by_name
    old = create_name("Phoma hedericola")
    added = create_name("Boeremia hedericola")

    resolve(added, current: NEW_NR)

    assert(old.reload.deprecated,
           "A synonym without an identifier should be found by name")
  end

  def test_newer_synonym_is_kept
    old = create_name("Phoma hedericola")
    added = create_name("Boeremia hedericola")

    assert_empty(resolve(added, current: NEW_NR,
                                record: new_record(year: "1950")),
                 "A synonym newer than the new Name should be kept")
    assert_not(old.reload.deprecated, "The synonym should stay accepted")
  end

  def test_new_name_is_deprecated_when_mb_accepts_the_synonym
    accepted = create_name("Phoma hedericola")
    added = create_name("Boeremia hedericola")

    assert_equal([added], resolve(added, current: OLD_NR),
                 "The new Name should be deprecated")
    assert(added.reload.deprecated, "The new Name should be deprecated")
    assert_not(accepted.reload.deprecated,
               "The synonym MB accepts should stay accepted")
    assert_empty(Comment.where(target: added),
                 "Deprecating the new Name should post no comment")
  end

  def test_deprecated_synonym_is_approved_when_mb_accepts_it
    accepted = create_name("Phoma hedericola")
    accepted.change_deprecated(true)
    accepted.save!
    added = create_name("Boeremia hedericola")

    resolve(added, current: OLD_NR)

    assert_not(accepted.reload.deprecated,
               "The synonym MB accepts should be approved")
    assert(added.reload.deprecated, "The new Name should be deprecated")
  end

  def test_locked_synonym_is_left_alone
    old = create_name("Phoma hedericola")
    old.update!(locked: true)
    added = create_name("Boeremia hedericola")

    assert_empty(resolve(added, current: NEW_NR),
                 "A locked synonym should not be deprecated")
    assert_not(old.reload.deprecated, "The locked synonym should stay")
  end

  def test_nothing_without_mycobank
    added = create_name("Boeremia hedericola")
    resolver = NameCompletion::SynonymResolver.new(
      name: added, record: new_record, mycobank: nil,
      client: FakeClient.new({})
    )

    assert_empty(resolver.resolve, "Without MB, nothing should change")
  end
end
