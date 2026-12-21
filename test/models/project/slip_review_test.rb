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
end
