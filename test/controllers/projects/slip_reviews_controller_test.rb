# frozen_string_literal: true

require("test_helper")

module Projects
  class SlipReviewsControllerTest < FunctionalTestCase
    def setup
      super
      @project = projects(:bolete_project) # admin: dick; member: mary
      @obs = observations(:detailed_unknown_obs)
      @failed_image, @read_image = @obs.images.order(:id).to_a
    end

    def test_index_lists_each_kind_of_problem
      failed = add_read(@failed_image, "failed", "error" => "Timed out")
      read = add_read(@read_image, "complete")
      scan = add_item("scan", "BLT-0001", "occurrence_full", @read_image)
      citation = add_item("citation", "395041744", "not_a_fungus")
      occurrence = occurrences(:occ_field_slip_one)
      @obs.update_column(:occurrence_id, occurrence.id)
      login("dick")

      get(:index, params: { project_id: @project.id })

      assert_response(:success)
      assert_select("#project_observation_subtabs a.active[href=?]",
                    project_slip_reviews_path(@project.id))
      assert_select("#failed_reads td", text: "Timed out")
      assert_select("#failed_reads form[action=?]",
                    image_field_slip_extract_path(failed.image_id))
      assert_select("#unreviewed_reads a[href=?]",
                    edit_image_field_slip_extract_path(read.image_id))
      assert_select("#unreviewed_reads form[action=?]",
                    mark_reviewed_project_slip_reviews_path(
                      @project.id, image_id: read.image_id
                    ))
      assert_select("#scan_problems td",
                    text: :field_slip_review_scan_occurrence_full.l)
      assert_select("#scan_problems form[action=?]",
                    settle_project_slip_review_path(@project.id, scan.id))
      assert_select("#citation_problems a[href=?]",
                    "#{Inat::Constants::SITE}/observations/395041744")
      assert_select("#citation_problems form[action=?]",
                    settle_project_slip_review_path(@project.id,
                                                    citation.id))
      assert_select("a[href=?]", permanent_observation_path(@obs.id))
      assert_select("#unreviewed_reads a[href=?]",
                    permanent_observation_path(
                      occurrence.primary_observation_id
                    ))
    end

    def test_index_with_nothing_to_review
      login("dick")

      get(:index, params: { project_id: @project.id })

      assert_select("p", text: :field_slip_review_none.l, count: 4)
    end

    def test_a_long_section_says_how_much_it_shows
      add_item("citation", "395041744", "not_a_fungus")
      add_item("citation", "395041745", "no_taxon")
      login("dick")

      review = Project::SlipReview.new(@project, limit: 1)
      Project::SlipReview.stub(:new, review) do
        get(:index, params: { project_id: @project.id })
      end

      assert_select("#citation_problems tbody tr", count: 1)
      assert_select("p", text: :field_slip_review_showing.l(shown: 1,
                                                            count: 2))
    end

    def test_members_who_are_not_admins_are_turned_away
      login("mary")

      get(:index, params: { project_id: @project.id })

      assert_redirected_to(project_path(@project))
      assert_flash_error
    end

    def test_settle
      item = add_item("citation", "395041744", "not_a_fungus")
      login("dick")

      post(:settle, params: { project_id: @project.id, id: item.id })

      assert_redirected_to(project_slip_reviews_path(@project.id))
      assert_equal(users(:dick), item.reload.settled_by)
      assert_not_nil(item.settled_at)
    end

    def test_mark_reviewed
      read = add_read(@read_image, "complete")
      login("dick")

      post(:mark_reviewed, params: { project_id: @project.id,
                                     image_id: read.image_id })

      assert_redirected_to(project_slip_reviews_path(@project.id))
      assert(read.reload.reviewed?)
      assert_equal(users(:dick), read.reviewed_by)
    end

    # A read of a photo on another Project's Observation stays as it was.
    def test_mark_reviewed_ignores_a_read_off_the_project
      image = images(:commercial_inquiry_image) # on no Observation
      read = add_read(image, "complete")
      login("dick")

      post(:mark_reviewed, params: { project_id: @project.id,
                                     image_id: image.id })

      assert_not(read.reload.reviewed?)
    end

    private

    def add_read(image, status, data = {})
      FieldSlipExtract.create!(image: image, user: users(:dick),
                               provider: "gemini", model: "test",
                               status: status, data: data)
    end

    def add_item(kind, code, reason, image = nil)
      FieldSlipReviewItem.create!(project: @project, observation: @obs,
                                  image: image, kind: kind, code: code,
                                  reason: reason)
    end
  end
end
