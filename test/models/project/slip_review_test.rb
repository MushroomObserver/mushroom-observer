# frozen_string_literal: true

require("test_helper")

class Project::SlipReviewTest < UnitTestCase
  def setup
    @project = projects(:bolete_project)
    @obs = observations(:detailed_unknown_obs)
    @failed_image, @read_image = @obs.images.order(:id).to_a
    FieldSlipExtract.create!(image: @failed_image, user: dick,
                             provider: "gemini", model: "test",
                             status: "failed")
    FieldSlipExtract.create!(image: @read_image, user: dick,
                             provider: "gemini", model: "test",
                             status: "complete")
    %w[395041744 395041745].each do |code|
      FieldSlipReviewItem.create!(project: @project, observation: @obs,
                                  kind: "citation", code: code,
                                  reason: "not_a_fungus")
    end
    @review = Project::SlipReview.new(@project)
  end

  def kinds(offset, limit)
    @review.rows(offset:, limit:).map(&:kind)
  end

  def test_counts_each_kind
    assert_equal({ failed_read: 1, scan: 0, citation: 2,
                   unreviewed_read: 1 }, @review.counts)
    assert_equal(4, @review.total)
  end

  def test_a_page_runs_across_kinds_in_order
    assert_equal([:failed_read, :citation, :citation, :unreviewed_read],
                 kinds(0, 10))
    assert_equal([:citation, :unreviewed_read], kinds(2, 10))
  end

  def test_a_page_stops_at_its_limit
    assert_equal([:failed_read, :citation], kinds(0, 2))
    assert_equal([:citation], kinds(2, 1))
  end
  # ---------- tidy! ----------

  def test_tidy_settles_a_scan_whose_observation_now_holds_the_slip
    occurrence = occurrences(:occ_field_slip_one)
    @obs.update_column(:occurrence_id, occurrence.id)
    held = scan(occurrence.field_slip.code)
    other = scan("EOL-9999")

    @review.tidy!

    assert_not_nil(held.reload.settled_at)
    assert_nil(held.settled_by)
    assert_nil(other.reload.settled_at)
  end

  def test_tidy_settles_a_citation_whose_copy_joined_the_occurrence
    occurrence = occurrences(:occ_field_slip_one)
    @obs.update_column(:occurrence_id, occurrence.id)
    copy = external_links(:imported_inat_obs_inat_link)
    cited = cite(copy.external_id)

    @review.tidy!
    assert_nil(cited.reload.settled_at, "copy not in the Occurrence yet")

    Observation.where(id: copy.target_id).
      update_all(occurrence_id: occurrence.id)
    @review.tidy!
    assert_not_nil(cited.reload.settled_at)
  end

  def test_tidy_drops_lapsed_claims_and_claims_on_nothing_listed
    listed = FieldSlipClaim.take(observation_id: @obs.id, user: dick)
    lapsed = FieldSlipClaim.take(
      observation_id: observations(:minimal_unknown_obs).id, user: dick
    )
    lapsed.update_column(:expires_at, 1.minute.ago)

    @review.tidy!
    assert(FieldSlipClaim.exists?(listed.id))
    assert_not(FieldSlipClaim.exists?(lapsed.id))

    FieldSlipExtract.update_all(reviewed_at: Time.zone.now)
    @project.field_slip_review_items.update_all(settled_at: Time.zone.now)
    @review.tidy!
    assert_not(FieldSlipClaim.exists?(listed.id))
  end

  # ---------- claims ----------

  def test_claims_for_the_rows_on_a_page
    claim = FieldSlipClaim.take(observation_id: @obs.id, user: dick)

    assert_equal({ @obs.id => claim },
                 @review.claims_for(@review.rows(offset: 0, limit: 10)))
  end

  def test_claim_next_row_skips_reads_others_hold
    other_obs, other_image = second_read
    FieldSlipClaim.take(observation_id: @obs.id, user: rolf)

    row = @review.claim_next_row(user: dick, except_image_id: nil)

    assert_equal(other_image.id, row.record.image_id)
    assert_equal(dick, FieldSlipClaim.holder(other_obs.id).user)
  end

  def test_claim_next_row_passes_over_a_read_claimed_meanwhile
    _other_obs, other_image = second_read
    taken = [false, true].each
    FieldSlipClaim.stub(:take, ->(**) { taken.next ? Object.new : nil }) do
      row = @review.claim_next_row(user: dick, except_image_id: nil)

      assert_equal(other_image.id, row.record.image_id)
    end
  end

  # The list shows scans before reads, so "Save and next" goes to a
  # scan first. The setup's citations carry no photo and are passed.
  def test_claim_next_row_follows_the_list_order
    item = scan("NEMF-14103")
    item.update!(image: @read_image)

    row = @review.claim_next_row(user: dick, except_image_id: nil)

    assert_equal(:scan, row.kind)
    assert_equal(item, row.record)
  end

  def test_claim_next_row_with_nothing_left
    assert_nil(@review.claim_next_row(user: dick,
                                      except_image_id: @read_image.id))
  end

  private

  def scan(code)
    FieldSlipReviewItem.create!(project: @project, observation: @obs,
                                kind: "scan", code: code,
                                reason: "occurrence_full")
  end

  def cite(code)
    FieldSlipReviewItem.create!(project: @project, observation: @obs,
                                kind: "citation", code: code,
                                reason: "not_a_fungus")
  end

  # A second Observation on the Project, with an unreviewed read.
  def second_read
    obs = observations(:minimal_unknown_obs)
    @project.observations << obs
    image = Image.create!(user: dick, when: Time.zone.today)
    obs.images << image
    FieldSlipExtract.create!(image: image, user: dick, provider: "gemini",
                             model: "test", status: "complete")
    [obs, image]
  end
end
