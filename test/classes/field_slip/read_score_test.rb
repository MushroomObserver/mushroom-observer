# frozen_string_literal: true

require("test_helper")

class FieldSlip::ReadScoreTest < UnitTestCase
  def setup
    @obs = observations(:minimal_unknown_obs)
    @obs.update_columns(collector: "Scott Shapiro", collector_user_id: nil,
                        notes: { Other_Codes: "\"iNat 386670839\":" \
                                              "https://www.inaturalist.org/" \
                                              "observations/386670839",
                                 MycoMap_Voucher_Number: "N26-9079" })
    @image = Image.create!(user: rolf, when: Time.zone.today)
    @obs.images << @image unless @obs.images.include?(@image)
  end

  def score(fields, confidence: {}, template: "mo")
    confidence = fields.keys.index_with { |_field| "high" }.merge(confidence)
    result = FieldSlip::Extractor::Result.new(
      provider: "gemini", model: "m", template: template, raw: {},
      fields: fields, confidence: confidence
    )
    FieldSlip::ReadScore.new(
      FieldSlipExtract.record(image: @image, user: rolf, prompt_version: "1",
                              result: result)
    )
  end

  def kinds(read_score)
    read_score.differences.to_h { |diff| [diff.field, diff.kind] }
  end

  def test_a_read_the_save_would_not_change_matches
    read = score({ "Collector" => "Scott Shapiro", "Date" => "2006-05-11",
                   "Location" => "Burbank, California, USA" })

    assert_empty(read.differences)
    assert_predicate(read, :matches?)
  end

  def test_the_same_value_written_another_way_still_matches
    @obs.update_columns(collector: "Scott Shapiro (sshapiro)")
    read = score({ "Collector" => "SCOTT SHAPIRO",
                   "Other Codes" => "iNat #386 670 839",
                   "MycoMap Voucher Number" => "9079" })

    assert_predicate(read, :matches?, read.differences.inspect)
  end

  def test_scoring_leaves_the_observation_unsaved
    score({ "Collector" => "Someone Else", "Substrate" => "wood" }).score

    @obs.reload
    assert_equal("Scott Shapiro", @obs.collector)
    assert_nil(@obs.notes[:Substrate])
  end

  def test_a_date_a_day_off_is_a_near_miss
    read = score({ "Date" => "2006-05-10" })

    assert_equal({ "Date" => :near }, kinds(read))
    assert_equal(24, read.score)
  end

  def test_the_day_the_observation_was_entered_is_a_default
    @obs.update_columns(when: @obs.created_at.to_date)
    read = score({ "Date" => "2006-05-10" })

    assert_equal({ "Date" => :adds }, kinds(read))
  end

  def test_the_owner_as_collector_is_a_default
    @obs.update_columns(collector: @obs.user.unique_text_name)

    assert_equal({ "Collector" => :adds },
                 kinds(score({ "Collector" => "Scott Shapiro" })))
  end

  def test_an_empty_notes_field_gets_added_to
    read = score({ "Substrate" => "wood" })

    assert_equal({ "Substrate" => :adds }, kinds(read))
    assert_equal(1, read.score)
  end

  def test_a_place_within_the_one_held_adds_to_it
    read = score({ "Location" => "Griffith Park, Burbank, California, USA" })

    assert_equal({ "Location" => :adds }, kinds(read))
  end

  def test_a_different_known_place_differs
    read = score({ "Location" => "Albion, California, USA" })

    assert_equal({ "Location" => :differs }, kinds(read))
  end

  def test_coordinates_are_held_to_four_places
    @obs.update_columns(lat: 34.1808, lng: -118.309)

    same = score({ "Latitude" => "34.18083", "Longitude" => "-118.30904" },
                 template: "nama")
    assert_empty(same.differences, "the extra places are dropped")

    off = score({ "Latitude" => "34.1858", "Longitude" => "-117.309" },
                template: "nama")
    assert_equal({ "Latitude" => :near, "Longitude" => :differs }, kinds(off))
  end

  def test_notes_close_in_spelling_are_a_near_miss
    @obs.update_columns(notes: { Substrate: "leaf litter",
                                 Habit: "gregarious" })

    assert_equal({ "Substrate" => :near, "Habit" => :format },
                 kinds(score({ "Substrate" => "leaf liter",
                               "Habit" => "Gregarious" })))
  end

  def test_names_against_a_proposed_genus
    @obs.update_columns(name_id: names(:agaricus).id)

    assert_equal({ "ID" => :adds },
                 kinds(score({ "ID" => "Agaricus campestris" })),
                 "a species of the proposed genus adds to it")
    assert_equal({ "ID" => :differs },
                 kinds(score({ "ID" => "Boletus edulis" })))
  end

  def test_an_identifier_a_digit_off_is_a_near_miss
    read = score({ "Other Codes" => "386670830" })

    assert_equal({ "Other Codes" => :near }, kinds(read))
    assert_equal(30, read.score)
  end

  def test_a_short_number_is_not_a_near_miss_of_a_long_one
    assert_equal({ "Other Codes" => :differs },
                 kinds(score({ "Other Codes" => "39" })))
  end

  def test_a_read_of_only_punctuation_reads_nothing
    assert_empty(score({ "Location" => "-", "Substrate" => "?" }).
                 differences)
  end

  def test_less_sure_reads_score_higher
    read = score({ "Other Codes" => "386670830" },
                 confidence: { "Other Codes" => "medium" })

    assert_equal(45, read.score)
  end

  def test_a_different_person_differs
    assert_equal({ "Collector" => :differs },
                 kinds(score({ "Collector" => "Dawn Andersson" })))
  end

  def test_an_initial_names_the_same_person
    @obs.update_columns(collector: "Dorothy C. Smullen (dcs)")
    assert_predicate(score({ "Collector" => "D. Smullen" }), :matches?)

    @obs.update_columns(collector: "D. Smullen")
    assert_predicate(score({ "Collector" => "Dorothy Smullen" }), :matches?)
  end

  # Initials can be misread as someone else's ("DPW" as "DHW").
  def test_an_id_by_the_project_knows_needs_a_person
    project = projects(:eol_project)
    project.add_observation(@obs)
    ProjectAlias.create!(project: project, name: "DHW", target: mary)
    read = score({ "ID By" => "DHW" })

    assert_not(read.settles_itself?)
    read.settle!

    assert_not(read.extract.reload.reviewed?)
    assert_nil(@obs.reload.notes[:Field_Slip_ID_By])
  end

  def test_an_unparsable_date_needs_a_person
    read = score({ "Date" => "July 30" })

    assert_equal(["Date"], read.unusable_fields)
    assert_not(read.settles_itself?)
  end

  def test_a_value_written_another_way_settles_and_is_kept
    @obs.update_columns(collector: "Dorothy C. Smullen (dcs)")
    read = score({ "Collector" => "D. Smullen" })

    assert_equal({ "Collector" => :format }, kinds(read))
    assert_predicate(read, :settles_itself?)
    read.settle!

    assert_equal("Dorothy C. Smullen (dcs)", @obs.reload.collector)
    assert_predicate(read.extract.reload, :reviewed?)
    assert_nil(read.extract.reviewed_by)
  end

  # The Observation's number may have been filled from this same read,
  # so agreeing with it confirms nothing until its copy is linked.
  def test_an_inat_number_with_no_copy_linked_needs_a_person
    read = score({ "Other Codes" => "iNat 386670839" })

    assert_equal({ "Other Codes" => :format }, kinds(read))
    assert_equal([:inat_not_linked], read.checks.problems.map(&:kind))
    assert_not(read.settles_itself?)
  end

  def test_an_inat_number_whose_copy_is_linked_settles
    ExternalLink.create!(user: rolf, target: @obs,
                         external_site: external_sites(:inaturalist),
                         external_id: "386670839", relationship: :import)

    assert_predicate(score({ "Other Codes" => "iNat 386670839" }),
                     :settles_itself?)
  end

  # "B" misread for "3": the read agrees with the number held, and the
  # Occurrence has that number's copy, so there is nothing to check.
  def test_a_misread_agreeing_with_a_linked_held_number_has_no_problem
    ExternalLink.create!(user: rolf, target: @obs,
                         external_site: external_sites(:inaturalist),
                         external_id: "386670839", relationship: :import)
    read = score({ "Other Codes" => "B86 670839" })

    assert_equal({ "Other Codes" => :format }, kinds(read))
    assert_empty(read.checks.problems)
    assert_predicate(read, :settles_itself?)
  end

  def test_a_photo_on_two_observations_needs_a_person
    observations(:coprinus_comatus_obs).images << @image
    read = score({})

    assert_predicate(read, :matches?)
    assert_not(read.settles_itself?)
    read.settle!

    assert_not(read.extract.reload.reviewed?)
  end

  def test_initials_nobody_knows_need_a_person
    read = score({ "ID By" => "QQQ" })

    assert_not(read.settles_itself?)
    read.settle!

    assert_not(read.extract.reload.reviewed?)
    assert_nil(@obs.reload.notes[:Field_Slip_ID_By])
  end

  def test_a_wrong_initial_or_surname_differs
    @obs.update_columns(collector: "Dorothy Smullen")

    assert_equal({ "Collector" => :differs },
                 kinds(score({ "Collector" => "J. Smullen" })))
    assert_equal({ "Collector" => :differs },
                 kinds(score({ "Collector" => "D. Smith" })))
  end

  def test_a_name_for_an_unidentified_observation_adds_one
    read = score({ "ID" => "Russula sp." })

    assert_equal({ "ID" => :adds }, kinds(read))
    assert_equal(4, read.score)
  end

  def test_the_proposed_name_matches
    assert_empty(score({ "ID" => "Fungi" }).differences)
  end

  def test_the_proposed_name_with_another_latin_ending_is_proposed
    @obs.update_columns(name_id: names(:coprinus_comatus).id)
    read = score({ "ID" => "Coprinus comata" })

    assert_equal({ "ID" => :format }, kinds(read))
    assert_equal("Coprinus comatus", read.proposed_name)
    assert_predicate(read, :settles_itself?)

    other = score({ "ID" => "Coprinus comatulus" })

    assert_equal({ "ID" => :differs }, kinds(other))
    assert_nil(other.proposed_name)
  end

  def test_a_misread_slip_code_is_a_near_miss
    code = @obs.field_slip.code
    misread = code.sub(/\d\z/) { |digit| ((digit.to_i + 1) % 10).to_s }

    assert_equal({ "Field Slip Code" => :near },
                 kinds(score({ "Field Slip Code" => misread })))
  end
end
