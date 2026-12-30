# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Images::Reuse
  class Index::PaneTest < ComponentTestCase
    def setup
      super
      @user = users(:rolf)
      @obs = observations(:minimal_unknown_obs)
    end

    def test_renders_grid_with_reuse_selections_wiring_and_title_row
      image = images(:in_situ_image)
      html = render_pane(objects: [image])

      assert_html(html, "#reuse_panel")
      assert_html(html, "strong", text: :image_reuse_modal_title_multi.l)
      assert_html(
        html,
        "[data-controller~='form-images--reuse-selections']" \
        "[data-form-images--reuse-selections-template-uri-value=" \
        "'#{routes.images_item_template_path(target_type: "Observation")}']"
      )
      assert_html(html, "#box_#{image.id}")
      assert_html(html, "input[type='checkbox'][value='#{image.id}']")
      assert_html(html, "[data-action='content-pane#close']")
      # The thumbnail itself is a plain preview -- "Use"/the checkbox
      # above is the only way to pick an image.
      assert_no_html(html, "a.stretched-link")
    end

    # A single-image target picks via its "Use" button -- no
    # checkboxes, so no need to wire the selections controller.
    def test_single_image_target_has_no_selections_wiring
      html = render_pane(target: users(:rolf), objects: [])

      assert_no_html(html, "[data-controller~='form-images--reuse-selections']")
    end

    def test_single_image_target_thumbnail_is_not_a_link
      image = images(:in_situ_image)
      html = render_pane(target: users(:rolf), objects: [image])

      assert_no_html(html, "a.stretched-link")
      assert_html(html, "[data-action='click->content-pane#stage:prevent']")
      assert_html(html, "strong", text: :image_reuse_modal_title.l)
    end

    def test_renders_all_users_toggle_and_inline_pagination
      html = render_pane(objects: [])

      assert_html(html, "select[data-action*='content-pane#refresh']")
      assert_includes(html, :show.ti.as_displayed)
    end

    private

    def render_pane(objects: [], all_users: false, target: @obs)
      render(Index::Pane.new(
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
