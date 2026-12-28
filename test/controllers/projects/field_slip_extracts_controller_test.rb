# frozen_string_literal: true

require("test_helper")

module Projects
  class FieldSlipExtractsControllerTest < FunctionalTestCase
    def setup
      super
      @project = projects(:bolete_project) # admin: dick; member: mary
      @obs = observations(:detailed_unknown_obs)
      @read_image = @obs.images.order(:id).second
    end

    def test_update_marks_the_read_reviewed
      read = add_read(@read_image)
      login("dick")

      patch(:update, params: { project_id: @project.id, id: read.id,
                               page: 2 })

      assert_redirected_to(
        project_field_slip_review_items_path(@project.id, page: 2)
      )
      assert(read.reload.reviewed?)
      assert_equal(users(:dick), read.reviewed_by)
    end

    # A read of a photo on another Project's Observation stays as it was.
    def test_update_ignores_a_read_off_the_project
      read = add_read(images(:commercial_inquiry_image)) # on no Observation
      login("dick")

      patch(:update, params: { project_id: @project.id, id: read.id })

      assert_not(read.reload.reviewed?)
    end

    def test_update_lets_go_of_the_users_claim
      read = add_read(@read_image)
      FieldSlipClaim.take(observation_id: @obs.id, user: users(:dick))
      login("dick")

      patch(:update, params: { project_id: @project.id, id: read.id })

      assert(read.reload.reviewed?)
      assert_nil(FieldSlipClaim.holder(@obs.id))
    end

    def test_update_refused_while_someone_else_holds_the_row
      read = add_read(@read_image)
      FieldSlipClaim.take(observation_id: @obs.id, user: users(:rolf))
      login("dick")

      patch(:update, params: { project_id: @project.id, id: read.id })

      assert_flash_warning
      assert_not(read.reload.reviewed?)
    end

    def test_members_who_are_not_admins_are_turned_away
      read = add_read(@read_image)
      login("mary")

      patch(:update, params: { project_id: @project.id, id: read.id })

      assert_redirected_to(project_path(@project))
      assert_not(read.reload.reviewed?)
    end

    private

    def add_read(image)
      FieldSlipExtract.create!(image: image, user: users(:dick),
                               provider: "gemini", model: "test",
                               status: "complete")
    end
  end
end
