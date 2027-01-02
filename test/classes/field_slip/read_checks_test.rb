# frozen_string_literal: true

require("test_helper")

class FieldSlip::ReadChecksTest < UnitTestCase
  def setup
    super
    @project = projects(:eol_project)
    @obs = observations(:minimal_unknown_obs)
    @image = Image.create!(user: rolf, when: Time.zone.today)
    @obs.images << @image unless @obs.images.include?(@image)
  end

  def checks(fields, copies: nil)
    result = FieldSlip::Extractor::Result.new(
      provider: "gemini", model: "m", template: "mo", raw: {},
      fields: fields, confidence: fields.transform_values { "high" }
    )
    FieldSlip::ReadChecks.new(
      FieldSlipExtract.record(image: @image, user: rolf, prompt_version: "1",
                              result: result),
      copies: copies
    )
  end

  def copies_of(numbers)
    numbers.each do |number|
      obs = Observation.create!(user: rolf, when: Time.zone.today,
                                where: "Somewhere", name: names(:fungi))
      @project.add_observation(obs)
      ExternalLink.create!(user: rolf, target: obs,
                           external_site: external_sites(:inaturalist),
                           external_id: number.to_s, relationship: :import)
    end
    FieldSlip::ProjectInatCopies.new(@project)
  end

  def test_a_linked_inat_number_passes
    ExternalLink.create!(user: rolf, target: @obs,
                         external_site: external_sites(:inaturalist),
                         external_id: "386668182", relationship: :import)
    read = checks({ "Other Codes" => "iNat 386668182" })

    assert_equal("386668182", read.inat_number)
    assert_predicate(read, :inat_linked?)
    assert_empty(read.problems)
  end

  def test_a_misread_number_suggests_the_copy_one_digit_away
    others = (1...FieldSlip::ProjectInatCopies::MIN_FOR_RANGE).
             map { |i| 386_700_000 + (i * 1000) }
    copies = copies_of([386_668_182, *others])

    near = checks({ "Other Codes" => "386668183" }, copies:).problems
    assert_equal([:inat_not_linked], near.map(&:kind))
    assert_equal("Other Codes", near.first.field)
    assert_equal(["386668182"], near.first.suggestion)

    far = checks({ "Other Codes" => "386448182" }, copies:).problems
    assert_equal([:inat_not_linked, :inat_out_of_range], far.map(&:kind))
    assert_nil(far.first.suggestion, "two digits off is no near miss")
  end

  def test_a_dropped_or_added_digit_suggests_the_copy
    copies = copies_of([386_667_488])

    dropped = checks({ "Other Codes" => "38667488" }, copies:).problems
    assert_equal(["386667488"], dropped.first.suggestion)

    added = checks({ "Other Codes" => "3866674888" }, copies:).problems
    assert_equal(["386667488"], added.first.suggestion)
  end

  def test_too_few_copies_give_no_range
    read = checks({ "Other Codes" => "999999999" },
                  copies: copies_of([386_668_182]))

    assert_equal([:inat_not_linked], read.problems.map(&:kind))
  end

  def test_a_number_written_in_another_field_is_checked
    read = checks({ "Notes" => "see 386 448 182" })

    assert_equal("386448182", read.inat_number)
    assert_equal(["Other Codes"], read.problems.map(&:field))
  end

  def test_a_code_field_with_no_digits_is_flagged
    read = checks({ "Other Codes" => "@swampwytch",
                    "MycoMap Voucher Number" => "N26-9079",
                    "Notes" => "cups" })

    assert_equal([["Other Codes", :not_a_code]],
                 read.problems.map { |problem| [problem.field, problem.kind] })
    assert_equal(read.problems, read.for_field("Other Codes"))
  end

  def test_the_copies_come_from_the_slip_project
    copies_of([386_668_182])
    read = checks({ "Field Slip Code" => "#{@project.field_slip_prefix}-1",
                    "Other Codes" => "386668183" })

    assert_equal(["386668182"], read.problems.first.suggestion)
  end
end
