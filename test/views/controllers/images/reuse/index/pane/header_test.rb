# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Images::Reuse
  class Index::Pane::HeaderTest < ComponentTestCase
    # Closing a multi-select pane means "done picking", not "go back"
    # -- the close button reads "Save choices" and opts out of the JS
    # rename to "Back to <page title>" (content-pane_controller.js).
    def test_multi_select_target_renders_title_and_save_choices_button
      html = render_header(target: observations(:minimal_unknown_obs))

      assert_html(html, "#content_pane_header[data-keep-label]")
      assert_html(html, "#content_pane_title",
                  text: :image_reuse_modal_title_multi.l)
      assert_html(html,
                  "#content_pane_close[data-action='content-pane#close']",
                  text: :image_reuse_save_choices.t)
    end

    def test_single_image_target_renders_singular_title_and_back_button
      html = render_header(target: users(:rolf))

      assert_no_html(html, "#content_pane_header[data-keep-label]")
      assert_html(html, "#content_pane_title",
                  text: :image_reuse_modal_title.l)
      assert_html(html,
                  "#content_pane_close[data-action='content-pane#close']",
                  text: :image_reuse_back_to_form.t)
    end

    private

    def render_header(target:)
      render(Index::Pane::Header.new(target: target))
    end
  end
end
