# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Images::Reuse
  class IndexTest < ComponentTestCase
    def setup
      super
      @user = users(:rolf)
      @obs = observations(:minimal_unknown_obs)
    end

    # Observation is a multi-select target, but a direct full-page
    # visit has no carousel for a checkbox to stage into -- same
    # per-image "Use" POST as a single-select target, no checkboxes.
    # It doesn't offer "All images" (see
    # Index::Grid::HIDDEN_ALL_USERS_TOGGLE_TARGETS), so it always gets
    # the pattern filter, not the id-entry form.
    def test_renders_use_button_grid_for_observation
      image = images(:in_situ_image)
      html = render_index(objects: [image])

      assert_html(html, "input[name='pattern']")
      assert_no_html(html, "input[name='image_reuse[img_id]']")
      assert_no_html(html, "input[type='checkbox']")
      assert_html(html, "#box_#{image.id}")
      assert_html(
        html,
        "form[action='#{routes.reuse_image_path(image.id,
                                                target_type: "Observation",
                                                target_id: @obs.id)}']"
      )
    end

    # Project's default view is the scoped pattern filter -- no
    # checkboxes either way.
    def test_renders_pattern_filter_grid_for_project
      project = projects(:eol_project)
      image = images(:in_situ_image)
      html = render_index(target: project, objects: [image])

      assert_html(html, "input[name='pattern']")
      assert_html(html, "#box_#{image.id}")
      assert_no_html(html, "input[type='checkbox']")
      assert_html(
        html,
        "form[action='#{routes.reuse_image_path(image.id,
                                                target_type: "Project",
                                                target_id: project.id)}']"
      )
    end

    # "All images" switches Project to the original click-to-attach
    # id-entry form.
    def test_renders_click_to_attach_grid_for_project_all_users
      project = projects(:eol_project)
      image = images(:in_situ_image)
      html = render_index(target: project, objects: [image],
                          all_users: true)

      assert_html(html, "input[name='image_reuse[img_id]']")
      assert_no_html(html, "input[name='pattern']")
    end

    def test_renders_all_users_toggle_with_both_options
      html = render_index(target: projects(:eol_project))

      assert_html(html, "select[name='all_users']")
      assert_html(html, "option[value='0'][selected]",
                  text: :image_reuse_just_yours.t.as_displayed)
      assert_html(html, "option[value='1']",
                  text: :image_reuse_all_users.t.as_displayed)
    end

    def test_all_users_true_selects_the_all_images_option
      html = render_index(target: projects(:eol_project), all_users: true)

      assert_html(html, "option[value='1'][selected]")
      assert_no_html(html, "option[value='0'][selected]")
    end

    def test_toggle_autosubmits_on_change
      project = projects(:eol_project)
      html = render_index(target: project)

      url = routes.images_reuse_path(target_type: "Project",
                                     target_id: project.id)
      assert_html(html,
                  "form[data-controller='autosubmit'][action='#{url}']")
      assert_html(html, "select[data-action='change->autosubmit#submit']")
    end

    # Observation doesn't offer the toggle.
    def test_hides_all_users_toggle_for_observation
      html = render_index

      assert_no_html(html, "select[name='all_users']")
    end

    private

    def render_index(target: @obs, objects: [], all_users: false)
      render(Index.new(
               target: target,
               user: @user,
               objects: objects,
               pagination_data: PaginationData.new,
               all_users: all_users
             ))
    end
  end
end
