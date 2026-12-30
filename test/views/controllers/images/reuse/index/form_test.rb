# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Images::Reuse
  class Index::FormTest < ComponentTestCase
    def setup
      super
      @obs = observations(:minimal_unknown_obs)
    end

    def test_renders_id_field_and_submit
      html = render_form(target: @obs)

      assert_html(html, "input[name='image_reuse[img_id]']")
      assert_html(html, "button[type='submit']",
                  text: :image_reuse_reuse.l.as_displayed)
    end

    def test_action_carries_placeholder_id_and_target_params
      html = render_form(target: @obs)

      expected = routes.reuse_image_path(
        Index::Form::PLACEHOLDER_ID,
        target_type: "Observation", target_id: @obs.id
      )
      assert_html(html, "form[action='#{expected}']")
    end

    def test_wires_id_sanitizer_stimulus_controller
      html = render_form(target: @obs)

      assert_html(html, "form[data-controller='id-sanitizer']" \
                        "[data-id-sanitizer-placeholder-value=" \
                        "'#{Index::Form::PLACEHOLDER_ID}']" \
                        "[data-action='submit->id-sanitizer#submit']")
      assert_html(html,
                  "input[data-id-sanitizer-target='input']")
    end

    def test_panel_mode_stages_via_get_instead_of_posting
      html = render_form(target: @obs, panel_mode: true)

      expected = routes.images_item_template_path(
        target_type: "Observation", target_id: @obs.id,
        image_id: Index::Form::PLACEHOLDER_ID
      )
      assert_html(html, "form[action='#{expected}'][method='get']")
      assert_html(
        html,
        "form[data-action='submit->id-sanitizer#submit " \
        "submit->form-images--reuse-panel#stage:prevent']"
      )
      assert_no_html(html, "input[name='authenticity_token']")
      assert_no_html(html, "input[name='_method']")
    end

    private

    def render_form(target:, panel_mode: false)
      render(Index::Form.new(target: target, panel_mode: panel_mode))
    end
  end
end
