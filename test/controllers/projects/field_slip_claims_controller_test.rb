# frozen_string_literal: true

require("test_helper")

module Projects
  class FieldSlipClaimsControllerTest < FunctionalTestCase
    def setup
      super
      @project = projects(:bolete_project) # admin: dick; member: mary
      @obs = observations(:detailed_unknown_obs)
    end

    def test_create
      login("dick")

      post(:create, params: { project_id: @project.id,
                              observation_id: @obs.id, page: 2 })

      assert_redirected_to(
        project_field_slip_review_items_path(@project.id, page: 2)
      )
      assert_equal(users(:dick), FieldSlipClaim.holder(@obs.id).user)
    end

    def test_create_refused_while_someone_else_holds_it
      FieldSlipClaim.take(observation_id: @obs.id, user: users(:rolf))
      login("dick")

      post(:create, params: { project_id: @project.id,
                              observation_id: @obs.id })

      assert_flash_warning
      assert_equal(users(:rolf), FieldSlipClaim.holder(@obs.id).user)
    end

    def test_create_ignores_an_observation_off_the_project
      login("dick")

      post(:create, params: {
             project_id: @project.id,
             observation_id: observations(:minimal_unknown_obs).id
           })

      assert_equal(0, FieldSlipClaim.count)
    end

    def test_destroy
      claim = FieldSlipClaim.take(observation_id: @obs.id, user: users(:dick))
      login("dick")

      delete(:destroy, params: { project_id: @project.id, id: claim.id })

      assert_redirected_to(project_field_slip_review_items_path(@project.id))
      assert_nil(FieldSlipClaim.holder(@obs.id))
    end

    def test_destroy_leaves_someone_elses_claim
      claim = FieldSlipClaim.take(observation_id: @obs.id, user: users(:rolf))
      login("dick")

      delete(:destroy, params: { project_id: @project.id, id: claim.id })

      assert_equal(users(:rolf), FieldSlipClaim.holder(@obs.id).user)
    end
  end
end
