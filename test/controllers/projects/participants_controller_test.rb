# frozen_string_literal: true

require("test_helper")

module Projects
  class ParticipantsControllerTest < FunctionalTestCase
    def setup
      super
      @project = projects(:falmouth_2023_09_project)
      @obs = @project.observations.order(:id).to_a
      @andrew = participants(:karwowski_participant)
      Observation::ParticipantSync.new(@obs[3]).assign!([@andrew])
      @obs[0].update_columns(collector: "Andy Karwowsky",
                             collector_user_id: nil)
      ObservationParticipant.where(observation: @obs[0]).delete_all
    end

    def test_index_for_admins_only
      login("rolf")
      get(:index, params: { project_id: @project.id })
      assert_redirected_to(project_path(@project.id))

      login("dick")
      get(:index, params: { project_id: @project.id })
      assert_response(:success)
      assert_select("#project_participants a[href='" \
                    "#{participant_path(@andrew.id)}']")
      assert_select("#project_participants a[href='" \
                    "#{observations_path(project: @project.id,
                                         participant: @andrew.id)}']",
                    text: "1")
      review = project_collector_review_path(project_id: @project.id)
      assert_select("#participant_reviews a[href='#{review}']")
    end

    def test_index_with_nothing_to_review
      @obs.each do |obs|
        obs.update_columns(collector: nil, collector_user_id: nil)
      end
      login("dick")
      get(:index, params: { project_id: @project.id })

      review = project_collector_review_path(project_id: @project.id)
      assert_select("#participant_reviews li", count: 2)
      assert_select("#participant_reviews a[href='#{review}']", count: 0)
    end
  end
end
