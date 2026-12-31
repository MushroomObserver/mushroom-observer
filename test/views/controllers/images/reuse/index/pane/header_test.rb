# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Images::Reuse
  class Index::Pane::HeaderTest < ComponentTestCase
    def test_multi_select_target_renders_title_and_back_button
      html = render_header(target: observations(:minimal_unknown_obs))

      assert_html(html, "#content_pane_header")
      assert_html(html, "#content_pane_title",
                  text: :image_reuse_modal_title_multi.l)
      assert_html(html,
                  "#content_pane_close[data-action='content-pane#close']",
                  text: :image_reuse_back_to_form.t)
    end

    def test_single_image_target_renders_singular_title
      html = render_header(target: users(:rolf))

      assert_html(html, "#content_pane_title",
                  text: :image_reuse_modal_title.l)
    end

    private

    def render_header(target:)
      render(Index::Pane::Header.new(target: target))
    end
  end
end
