# frozen_string_literal: true

require("test_helper")

class CollapseToggleButtonTest < ComponentTestCase
  def test_renders_button_element
    html = render_it

    assert_html(html, "button[type='button']")
  end

  def test_data_toggle_collapse
    html = render_it

    assert_html(html, "button[data-toggle='collapse']")
  end

  def test_data_target_matches_target_id
    html = render_it

    assert_html(html, "button[data-target='#help_foo']")
  end

  def test_aria_controls_matches_target_id
    html = render_it

    assert_html(html, "button[aria-controls='help_foo']")
  end

  def test_aria_expanded_true_when_not_collapsed
    html = render_it(collapsed: false)

    assert_html(html, "button[aria-expanded='true']")
  end

  def test_aria_expanded_false_when_collapsed
    html = render_it(collapsed: true)

    assert_html(html, "button[aria-expanded='false']")
  end

  def test_collapsed_false_omits_collapsed_class
    html = render_it(collapsed: false)

    assert_no_html(html, "button.collapsed")
  end

  def test_collapsed_true_adds_collapsed_class
    html = render_it(collapsed: true)

    assert_html(html, "button.collapsed")
  end

  def test_extra_data_attrs_merged
    html = render_it(data: { role: "edit_api_key" })

    assert_html(html, "button[data-role='edit_api_key']")
    assert_html(html, "button[data-toggle='collapse']")
  end

  # Caller-supplied aria attrs merge alongside the computed
  # expanded:/controls: pair, instead of being silently dropped.
  def test_extra_aria_attrs_merged
    html = render_it(aria: { label: "Toggle details" })

    assert_html(html, "button[aria-label='Toggle details']")
    assert_html(html, "button[aria-expanded='false']")
    assert_html(html, "button[aria-controls='help_foo']")
  end

  # A caller can't override expanded:/controls: through aria: -- they
  # always come from collapsed:/target_id:, not whatever a caller
  # passes, so the two can't drift out of sync with the toggle's state.
  def test_caller_cannot_override_computed_aria_keys
    html = render_it(aria: { expanded: "bogus", controls: "bogus" })

    assert_html(html, "button[aria-expanded='false']")
    assert_html(html, "button[aria-controls='help_foo']")
  end

  def test_icon_kwarg_renders_icon_in_button
    html = render_it(icon: :info)

    assert_html(html, "button svg.mo-icon-info")
  end

  def test_open_text_renders_collapse_toggle_open_span
    html = render_it(open_text: "Hide details")

    assert_html(html, "button .collapse-toggle-open", text: "Hide details")
  end

  def test_closed_text_renders_collapse_toggle_closed_span
    html = render_it(closed_text: "Show details")

    assert_html(html, "button .collapse-toggle-closed",
                text: "Show details")
  end

  def test_no_content_kwargs_renders_empty_button
    html = render_it

    assert_no_html(html, "button span")
  end

  def test_yields_block_content
    html = render(
      Class.new(Components::Base) do
        def view_template
          render(::Components::Button::CollapseToggle.new(
                   target_id: "t"
                 )) { span { plain("inner") } }
        end
      end.new
    )

    assert_html(html, "button > span", text: "inner")
  end

  private

  def render_it(target_id: "help_foo", **)
    render(Components::Button::CollapseToggle.new(target_id:, **))
  end
end
