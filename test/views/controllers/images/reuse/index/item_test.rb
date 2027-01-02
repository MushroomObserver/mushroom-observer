# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Images::Reuse
  class Index::ItemTest < ComponentTestCase
    def setup
      super
      @user = users(:rolf)
      @image = images(:in_situ_image)
      @obs = observations(:minimal_unknown_obs)
    end

    def test_renders_box_id_badge_and_non_link_thumbnail
      html = render_item

      assert_html(html, "#box_#{@image.id}")
      assert_html(html, "button", text: @image.id.to_s)
      # The thumbnail is a plain preview -- the footer action is the
      # only way to pick this image.
      assert_no_html(html, "a.stretched-link")
    end

    def test_when_who_shows_date_only_by_default
      html = render_item

      assert_html(html, ".nowrap-ellipsis", text: @image.when.web_date)
      assert_no_html(html, "a[class^='user_link_']")
    end

    def test_when_who_shows_user_link_when_all_users
      html = render_item(all_users: true)

      assert_html(html, "a.user_link_#{@image.user.id}" \
                        "[href='#{routes.user_path(@image.user.id)}']")
    end

    def test_multi_select_in_pane_renders_checkbox_not_use_button
      html = render_item(target: @obs, multi_select: true, pane_mode: true)

      assert_html(
        html,
        "input[type='checkbox'][name='image_ids[]'][value='#{@image.id}']" \
        "[data-action='change->form-images--reuse-selections#toggle']" \
        "[data-checkbox-zone-target='checkbox']"
      )
      assert_html(html, "label.stretched-checkbox")
      assert_html(html,
                  "[data-controller='checkbox-zone']" \
                  "[data-action='click->checkbox-zone#toggle']")
      assert_no_html(html, "button[type='submit']", text: :use.ti)
    end

    # No carousel to stage into outside the pane -- falls back to the
    # same immediate "Use" POST a single-image target gets.
    def test_multi_select_outside_pane_renders_use_button_not_checkbox
      html = render_item(target: @obs, multi_select: true)

      expected = routes.reuse_image_path(
        @image.id, target_type: "Observation", target_id: @obs.id
      )
      assert_html(html, "form[action='#{expected}'][method='post']")
      assert_html(html, "button[type='submit']", text: :use.ti)
      assert_no_html(html, "input[type='checkbox']")
    end

    def test_single_target_use_button_posts_to_attach_path
      html = render_item(target: users(:mary))

      expected = routes.reuse_image_path(
        @image.id, target_type: "User", target_id: users(:mary).id
      )
      assert_html(html, "form[action='#{expected}'][method='post']")
      assert_html(html, "button[type='submit']", text: :use.ti)
      assert_no_html(html, "[data-action*='content-pane#stage']")
      assert_no_html(html, "[data-controller*='checkbox-zone']")
    end

    def test_pane_mode_renders_stage_button_instead_of_posting
      html = render_item(target: users(:mary), pane_mode: true)

      stage_path = Index::IDForm.stage_path_for(@image.id, users(:mary))
      assert_html(
        html,
        "[data-action='click->content-pane#stage:prevent']" \
        "[data-content-pane-url-param='#{stage_path}']"
      )
      assert_no_html(html, "form[method='post']")
    end

    private

    def render_item(target: @obs, all_users: false, multi_select: false,
                    pane_mode: false)
      render(Index::Item.new(
               image: @image, target: target, user: @user,
               all_users: all_users, multi_select: multi_select,
               pane_mode: pane_mode
             ))
    end
  end
end
