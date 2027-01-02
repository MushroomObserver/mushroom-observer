# frozen_string_literal: true

require "test_helper"

class ObservationFragmentMarkAsReviewedToggleTest < ComponentTestCase
  # Default params, unreviewed (nil) state -- one render covers outer
  # wrapper id/class/no-click-action, the form's id/method/turbo/data
  # attributes, the PUT method field, the hidden sidecar, the checkbox
  # itself, and the label's class/text/no-click-action.
  def test_renders_with_default_parameters
    html = render_component(observation_view: build_obs_view(123))

    assert_html(html,
                "div#caption_reviewed_toggle_123.d-inline" \
                "[data-controller~='reviewed-toggle']")
    assert_no_html(html, "div#caption_reviewed_toggle_123[data-action]")
    assert_html(html,
                "form#caption_reviewed_form_123[method='post']" \
                "[data-turbo='true']" \
                "[data-reviewed-toggle-target='form']")
    assert_html(html, "input[type='hidden'][name='_method'][value='put']")
    assert_html(html,
                "input[type='hidden']" \
                "[name='observation_view[reviewed]'][value='0']")
    assert_html(html,
                "input#caption_reviewed_123_lb[type='checkbox']" \
                "[name='observation_view[reviewed]'][value='1']" \
                "[data-action='reviewed-toggle#submitForm']")
    assert_no_html(html, "input#caption_reviewed_123_lb[checked]")
    assert_html(html, "label.caption-reviewed-link",
                text: :mark_as_reviewed.l)
    assert_no_html(html, "label[data-action]")
  end

  def test_renders_with_custom_selector
    html = render_component(observation_view: build_obs_view(456),
                            selector: "box_reviewed")

    assert_html(html, "div#box_reviewed_toggle_456")
    assert_html(html, "form#box_reviewed_form_456")
    assert_html(html, "input#box_reviewed_456_lb[type='checkbox']")
    assert_html(html, "label", text: :mark_as_reviewed.l)
  end

  # "stretched-checkbox" brings the click-anywhere-in-the-zone
  # toggle (checkbox-zone_controller.js) along with it, composed
  # onto the same wrapper div reviewed-toggle already controls.
  def test_stretched_checkbox_label_class
    html = render_component(observation_view: build_obs_view(789),
                            label_class: "stretched-checkbox")

    assert_html(html,
                "div#caption_reviewed_toggle_789" \
                "[data-controller='reviewed-toggle checkbox-zone']" \
                "[data-action='click->checkbox-zone#toggle']")
    assert_html(html, "label.caption-reviewed-link.stretched-checkbox")
    assert_html(html,
                "input[data-checkbox-zone-target='checkbox']" \
                "[data-action='reviewed-toggle#submitForm']")
  end

  def test_renders_with_reviewed_true
    html = render_component(observation_view: build_obs_view(111,
                                                             reviewed: true))

    assert_html(html, "label", text: :marked_as_reviewed.l)
    assert_html(html, "input#caption_reviewed_111_lb[checked]")
  end

  # Confirms selector/label_class/reviewed-state combine correctly --
  # the per-param tests above can't catch an interaction bug between
  # them.
  def test_all_parameters_together
    html = render_component(
      observation_view: build_obs_view(999, reviewed: true),
      selector: "custom_selector",
      label_class: "custom-class"
    )

    assert_html(html, "div#custom_selector_toggle_999")
    assert_html(html, "form#custom_selector_form_999")
    assert_html(html, "input#custom_selector_999_lb[checked]")
    assert_html(html, "label.caption-reviewed-link.custom-class",
                text: :marked_as_reviewed.l)
  end

  private

  def build_obs_view(obs_id, reviewed: nil)
    ObservationView.new(observation_id: obs_id, reviewed: reviewed)
  end

  def render_component(**)
    render(Components::ObservationFragment::MarkAsReviewedToggle.new(**))
  end
end
