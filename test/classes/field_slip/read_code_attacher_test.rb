# frozen_string_literal: true

require("test_helper")

class FieldSlip::ReadCodeAttacherTest < UnitTestCase
  def setup
    @obs = observations(:minimal_unknown_obs)
    @obs.update!(occurrence: nil)
    @image = Image.create!(user: @obs.user, when: Time.zone.today)
    @obs.images << @image
  end

  def test_attaches_the_read_code_to_the_scanned_observation
    assert_equal(:attached, attach(read("OPEN-0219")))

    assert_equal("OPEN-0219", @obs.reload.field_slip.code)
    assert_includes(projects(:open_membership_project).observations.reload,
                    @obs)
  end

  # The read wins over the QR codes: the photo can hold a background
  # slip whose QR zbar listed first.
  def test_the_read_code_wins_over_the_qr_code
    attach(read("OPEN-0219"), qr_codes: %w[OPEN-0007])

    assert_equal("OPEN-0219", @obs.reload.field_slip.code)
  end

  def test_one_qr_code_stands_in_for_a_read_with_no_code
    attach(read(nil), qr_codes: %w[OPEN-0219])

    assert_equal("OPEN-0219", @obs.reload.field_slip.code)
  end

  def test_two_qr_codes_do_not_stand_in_for_a_read_with_no_code
    assert_nil(attach(read(nil), qr_codes: %w[OPEN-0219 OPEN-0007]))

    assert_nil(@obs.reload.occurrence)
  end

  def test_a_linked_observation_is_left_alone
    @obs.field_slip = FieldSlip.find_or_create_by_code("OPEN-0800", @obs.user)
    @obs.save!

    assert_nil(attach(read("OPEN-0219")))
    assert_equal("OPEN-0800", @obs.reload.field_slip.code)
  end

  # Without a scan naming the Observation, a photo on several of them
  # is ambiguous.
  def test_a_shared_photo_attaches_nothing_without_a_scan
    observations(:coprinus_comatus_obs).images << @image

    assert_nil(FieldSlip::ReadCodeAttacher.attach(extract: read("OPEN-0219"),
                                                  user: @obs.user))
    assert_nil(@obs.reload.occurrence)
  end

  def test_an_import_copy_joins_the_occurrence_of_an_in_use_slip
    native = slip_holder("OPEN-0900")
    @obs.update!(reflected_at: Time.zone.now)

    attach(read("OPEN-0900"))

    assert_equal(native.reload.occurrence, @obs.reload.occurrence)
    assert_equal(native.id, @obs.occurrence.primary_observation_id)
  end

  # The slip stays in its Project; the copy's date is the violation.
  def test_an_import_copy_breaking_the_constraints_keeps_the_slip
    native = slip_holder("OPEN-0903")
    project = projects(:open_membership_project)
    project.update!(start_date: Date.new(2000, 1, 1),
                    end_date: Date.new(2100, 1, 1))
    @obs.update!(reflected_at: Time.zone.now, when: Date.new(1990, 1, 1))

    attach(read("OPEN-0903"))

    assert_equal(project, native.reload.field_slip.project)
    assert_equal(native.occurrence, @obs.reload.occurrence)
    assert_includes(project.observations.reload, @obs)
    assert(project.violates_constraints?(@obs))
  end

  def test_anyone_else_leaves_an_in_use_slip_alone
    slip_holder("OPEN-0901")

    extract = read("OPEN-0901")
    attach(extract)

    assert_nil(@obs.reload.occurrence)
    item = FieldSlipReviewItem.find_by(observation: @obs)
    assert_equal(%w[scan OPEN-0901 in_use], [item.kind, item.code, item.reason])
    assert_equal(extract.image, item.image)
    assert_equal(FieldSlip.find_by(code: "OPEN-0901").project, item.project)
  end

  private

  def attach(extract, qr_codes: [])
    FieldSlip::ReadCodeAttacher.attach(extract: extract, user: @obs.user,
                                       observation: @obs, qr_codes: qr_codes)
  end

  def read(code)
    fields = code ? { "Field Slip Code" => code } : {}
    FieldSlipExtract.record(
      image: @image, user: @obs.user, prompt_version: "1",
      result: FieldSlip::Extractor::Result.new(
        provider: "g", model: "m", raw: {}, confidence: {}, template: "mo",
        fields: fields
      )
    )
  end

  def slip_holder(code)
    native = observations(:coprinus_comatus_obs)
    native.update!(occurrence: nil)
    native.field_slip = FieldSlip.find_or_create_by_code(code, native.user)
    native.save!
    native
  end
end
