# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Images::Reuse
  class Index::PanelTest < ComponentTestCase
    def setup
      super
      @user = users(:rolf)
      @obs = observations(:minimal_unknown_obs)
    end

    def test_renders_grid_with_reuse_selections_wiring_and_back_button
      image = images(:in_situ_image)
      html = render_panel(objects: [image])

      assert_html(
        html,
        "[data-controller~='form-images--reuse-selections']" \
        "[data-form-images--reuse-selections-template-uri-value=" \
        "'#{routes.images_item_template_path(target_type: "Observation")}']"
      )
      assert_html(html, "#box_#{image.id}")
      assert_html(html, "input[type='checkbox'][value='#{image.id}']")
      assert_html(
        html, "[data-action='form-images--reuse-panel#close']"
      )
    end

    # A single-image target's grid stays click-to-attach -- no
    # checkboxes, so no need to wire the selections controller.
    def test_single_image_target_has_no_selections_wiring
      html = render_panel(target: users(:rolf), objects: [])

      assert_no_html(html, "[data-controller~='form-images--reuse-selections']")
    end

    def test_renders_all_users_toggle_and_inline_pagination
      html = render_panel(objects: [])

      assert_html(html,
                  "select[data-action*='form-images--reuse-panel#refresh']")
      assert_includes(html, :show.ti.as_displayed)
    end

    private

    def render_panel(objects: [], all_users: false, target: @obs)
      render(Index::Panel.new(
               target: target,
               user: @user,
               objects: objects,
               pagination_data: PaginationData.new,
               all_users: all_users,
               request_url: "http://test.host/images/reuse"
             ))
    end
  end
end
