# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Images::Reuse
  class Index::PatternFilterTest < ComponentTestCase
    def setup
      super
      @obs = observations(:minimal_unknown_obs)
    end

    def test_renders_pattern_field_and_submit
      html = render_form(target: @obs)

      assert_html(html, "input[name='pattern']")
      assert_html(html, "button[type='submit']",
                  text: :image_reuse_search.l.as_displayed)
    end

    def test_echoes_current_pattern_value
      html = render_form(target: @obs, pattern: "amanita")

      assert_html(html, "input[name='pattern'][value='amanita']")
    end

    def test_action_carries_target_params_via_get
      html = render_form(target: @obs)

      expected = routes.images_reuse_path(
        target_type: "Observation", target_id: @obs.id
      )
      assert_html(html, "form[action='#{expected}'][method='get']")
      assert_no_html(html, "input[name='authenticity_token']")
      assert_no_html(html, "input[name='_method']")
    end

    def test_pane_mode_refreshes_instead_of_navigating
      html = render_form(target: @obs, pane_mode: true)

      assert_html(
        html,
        "form[data-action='submit->content-pane#refresh:prevent']"
      )
    end

    def test_full_page_mode_has_no_pane_action
      html = render_form(target: @obs)

      assert_no_html(html, "form[data-action]")
    end

    private

    def render_form(target:, pane_mode: false, pattern: nil)
      render(Index::PatternFilter.new(target: target, pane_mode: pane_mode,
                                      pattern: pattern))
    end
  end
end
