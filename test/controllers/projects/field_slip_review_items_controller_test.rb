# frozen_string_literal: true

require("test_helper")

module Projects
  class FieldSlipReviewItemsControllerTest < FunctionalTestCase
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
      assert_head_title(
        :field_slip_review_title.l(title: @project.title)
      )
      assert_select("#project_observation_subtabs a.active[href=?]",
                    project_field_slip_review_items_path(@project.id))
      assert_equal(
        [:field_slip_review_kind_failed_read.l,
         :field_slip_review_kind_scan.l,
         :field_slip_review_kind_citation.l,
         :field_slip_review_kind_unreviewed_read.l],
        css_select("#slip_review tbody tr td:first-child").map(&:text),
        "one table, the type in each row, failures first"
      )
      assert_select("#slip_review_counts li",
                    text: :field_slip_review_scan_problems.l(count: 1))
      assert_select("#slip_review td", text: "Timed out")
      assert_select("#slip_review form[action=?]",
                    image_field_slip_extract_path(
                      failed.image_id, review: @project.id, page: 1
                    ))
      assert_select("#slip_review a[href=?]",
                    edit_image_field_slip_extract_path(
                      read.image_id, review: @project.id, page: 1
                    ))
      assert_select("#slip_review form[action=?]",
                    project_field_slip_extract_path(@project.id, read.id,
                                                    page: 1))
      assert_select("#slip_review a[href=?]",
                    edit_image_field_slip_extract_path(
                      @read_image.id, review: @project.id, page: 1,
                                      item: scan.id
                    ))
      assert_select("#slip_review td",
                    text: :field_slip_review_scan_occurrence_full.l)
      assert_select("#slip_review form[action=?]",
                    project_field_slip_review_item_path(@project.id, scan.id,
                                                        page: 1))
      assert_select("#slip_review a[href=?]",
                    "#{Inat::Constants::SITE}/observations/395041744")
      assert_select("#slip_review form[action=?]",
                    project_field_slip_review_item_path(@project.id,
                                                        citation.id, page: 1))
      assert_select("#slip_review a[href=?]",
                    permanent_observation_path(
                      occurrence.primary_observation_id
                    ))
    end

    def test_index_with_nothing_to_review
      login("dick")

      get(:index, params: { project_id: @project.id })

      assert_select("p", text: :field_slip_review_none.l)
      assert_select("#slip_review", count: 0)
    end

    def test_a_long_project_title_is_shortened
      @project.update_column(:title, "A Foray Title ".ljust(100, "x"))
      login("dick")

      get(:index, params: { project_id: @project.id })

      assert_head_title(
        :field_slip_review_title.l(title: @project.title.truncate(60))
      )
    end

    def test_index_pages_across_kinds
      add_read(@read_image, "complete")
      add_item("citation", "395041744", "not_a_fungus")
      login("dick")

      get_page(2)

      assert_select("#slip_review tbody tr", count: 1)
      assert_select("#slip_review td",
                    text: :field_slip_review_kind_unreviewed_read.l)
    end

    def test_a_page_past_the_end_shows_the_last_page
      add_item("citation", "395041744", "not_a_fungus")
      add_item("citation", "395041745", "no_taxon")
      login("dick")

      get_page(5)

      assert_select("#slip_review tbody tr", count: 1)
      assert_select("#slip_review td",
                    text: :field_slip_review_citation_no_taxon.l)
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

      patch(:update, params: { project_id: @project.id, id: item.id,
                               page: 2 })

      assert_redirected_to(
        project_field_slip_review_items_path(@project.id, page: 2)
      )
      assert_equal(users(:dick), item.reload.settled_by)
      assert_not_nil(item.settled_at)
    end

    def test_the_claimed_box_shows_who_holds_each_row
      add_read(@read_image, "complete")
      login("dick")

      get(:index, params: { project_id: @project.id })
      assert_select("#slip_review form[action=?] input[type=checkbox]" \
                    "[name='slip_review_claim[claimed]']",
                    project_field_slip_claims_path(@project.id))
      assert_select("#slip_review input[type=checkbox][checked]", count: 0)

      claim = FieldSlipClaim.take(observation_id: @obs.id, user: users(:dick))
      get(:index, params: { project_id: @project.id })
      assert_select("#slip_review form[action=?] " \
                    "input[type=checkbox][checked]",
                    project_field_slip_claim_path(@project.id, claim.id))
      assert_select("#slip_review input[name='_method'][value='delete']")
      assert_select("#slip_review input[type=checkbox][disabled]", count: 0)

      FieldSlipClaim.where(observation_id: @obs.id).
        update_all(user_id: users(:rolf).id)
      get(:index, params: { project_id: @project.id })
      assert_select("#slip_review input[type=checkbox][checked][disabled]")
      assert_select("#slip_review small", text: /\AClaimed by rolf until/)
    end

    def test_settle_refused_while_someone_else_holds_the_row
      item = add_item("citation", "395041744", "not_a_fungus")
      FieldSlipClaim.take(observation_id: @obs.id, user: users(:rolf))
      login("dick")

      patch(:update, params: { project_id: @project.id, id: item.id })

      assert_flash_warning
      assert_nil(item.reload.settled_at)
    end

    private

    # One row a page, so a couple of rows make several pages.
    def get_page(number)
      pagination = PaginationData.new(number_arg: :page, number: number,
                                      num_per_page: 1)
      @controller.stub(:number_pagination_data, pagination) do
        get(:index, params: { project_id: @project.id, page: number })
      end
    end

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
