# frozen_string_literal: true

require("test_helper")

class FieldSlipReviewItemTest < UnitTestCase
  def setup
    @project = projects(:bolete_project) # field_slip_prefix: "BLT"
    @obs = observations(:minimal_unknown_obs)
  end

  def test_a_scan_refusal_is_filed_under_the_prefix_project
    item = FieldSlipReviewItem.record_scan!(
      observation: @obs, image: nil, code: " blt-0042 ", result: :in_use
    )

    assert_equal([@project, "scan", "BLT-0042", "in_use"],
                 [item.project, item.kind, item.code, item.reason])
    assert_includes(FieldSlipReviewItem.unsettled, item)
  end

  def test_a_scan_refusal_goes_to_the_slips_event_project
    slip = FieldSlip.find_or_create_by_code("BLT-0043", @obs.user)
    event = projects(:eol_project)
    slip.update_column(:project_id, event.id)

    item = FieldSlipReviewItem.record_scan!(
      observation: @obs, image: nil, code: slip.code,
      result: :occurrence_full
    )

    assert_equal(event, item.project)
  end

  def test_a_clean_attach_or_an_unknown_prefix_records_nothing
    assert_nil(FieldSlipReviewItem.record_scan!(
                 observation: @obs, image: nil, code: "BLT-0044",
                 result: :attached
               ))
    assert_nil(FieldSlipReviewItem.record_scan!(
                 observation: @obs, image: nil, code: "ZZZQ-0044",
                 result: :in_use
               ))
    assert_equal(0, FieldSlipReviewItem.count)
  end

  # Met again, a problem keeps its row, its photo and its settlement.
  def test_a_problem_met_again_updates_its_row
    image = images(:in_situ_image)
    first = record("not_a_fungus", image: image)
    first.settle!(mary)

    again = record("seen_too_far_away")

    assert_equal(first.id, again.id)
    assert_equal("seen_too_far_away", again.reason)
    assert_equal(image, again.image)
    assert_equal(mary, again.settled_by)
    assert_not_includes(FieldSlipReviewItem.unsettled, again)
  end

  def test_kind_must_be_known
    item = FieldSlipReviewItem.new(project: @project, observation: @obs,
                                   kind: "other", code: "1", reason: "x")

    assert_not(item.valid?)
  end

  private

  def record(reason, image: nil)
    FieldSlipReviewItem.record!(project: @project, observation: @obs,
                                image: image, kind: "citation",
                                code: 395_041_744, reason: reason)
  end
end
