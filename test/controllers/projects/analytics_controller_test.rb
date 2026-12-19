# frozen_string_literal: true

require("test_helper")

module Projects
  class AnalyticsControllerTest < FunctionalTestCase
    # open_membership_project holds six Observations, two of them on
    # field slips with no stored read and no notes fields.
    def test_index
      project = projects(:open_membership_project)
      login
      get(:index, params: { project_id: project.id })

      assert_response(:success)
      assert_select("a.analytics_link[href=?]",
                    project_analytics_path(project_id: project.id))
      assert_select(".table-analytics_overview a[href=?]",
                    observations_path(project: project.id),
                    text: Project::Analytics.new(project).
                          observation_count.to_s)
      assert_select(".table-analytics_attached_records a[href=?]",
                    observations_path(project: project.id,
                                      has_field_slips: true))
      assert_select(".table-analytics_attached_records a[href=?]",
                    observations_path(project: project.id,
                                      occurrence_has_sequences: false))
      assert_select(".table-analytics_location_data th:first-child", text: "")
      assert_select(".table-analytics_field_slip_data th:first-child",
                    text: :project_analytics_field.l)
      assert_select(".table-analytics_field_slip_data td",
                    text: :project_analytics_collector.l)
      assert_bars
    end

    def test_index_links_slip_fields_and_key_data
      project = projects(:open_membership_project)
      slip_obs = observations(:owner_accepts_general_questions)
      slip_obs.update_columns(notes: { Substrate: "wood" }, lat: nil,
                              location_id: locations(:burbank).id)
      locations(:burbank).update_column(:box_area, 5000)
      login
      get(:index, params: { project_id: project.id })

      assert_select(".table-analytics_field_slip_data a[href=?]",
                    observations_path(project: project.id,
                                      has_field_slips: true,
                                      occurrence_has_notes_fields:
                                        "Substrate"))
      assert_select(".table-analytics_field_slip_data a[href=?]",
                    observations_path(project: project.id,
                                      has_field_slips: true,
                                      occurrence_has_slip_collector: false))
      assert_select(
        ".table-analytics_location_data a[href=?]",
        observations_path(project: project.id,
                          occurrence_has_lat_lng: false,
                          occurrence_at_locations: [locations(:burbank).id])
      )
      assert_select(".table-analytics_attached_records a[href=?]",
                    observations_path(project: project.id,
                                      occurrence_has_herbarium_records:
                                        false))
    end

    def test_index_without_a_slip_prefix_shows_no_slip_sections
      project = projects(:lone_wolf_project)
      login
      get(:index, params: { project_id: project.id })

      assert_response(:success)
      assert_select(".table-analytics_overview")
      assert_select(".table-analytics_attached_records")
      assert_select(".table-analytics_location_data")
      assert_select(".table-analytics_attached_records td",
                    text: :project_analytics_slips.l, count: 0)
      assert_select(".table-analytics_field_slip_data", count: 0)
    end

    def test_index_unknown_project
      login
      get(:index, params: { project_id: 0 })

      assert_redirected_to(projects_path)
    end

    private

    # Distinct Observations is a full bar, Excluded has none, and a
    # with/without row is a green segment then a red one.
    def assert_bars
      assert_select(".table-analytics_overview tr", 4)
      assert_select(".table-analytics_overview .analytics-bar", 2)
      assert_select(".table-analytics_overview th.analytics-counts")
      assert_select(".table-analytics_attached_records th.analytics-count", 2)
      assert_select(".table-analytics_overview " \
                    ".progress-bar-success[style='width: 100.0%']")
      assert_select(".table-analytics_attached_records .analytics-bar") do
        assert_select(".progress-bar-success + .progress-bar-danger")
      end
    end
  end
end
