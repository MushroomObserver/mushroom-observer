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

    assert_html(html, ".mo-icon-info")
  end

  def test_open_and_closed_text_render_swapped_spans
    html = render_it(open_text: "Hide details", closed_text: "Show details")

    assert_html(html, ".collapse-toggle-open", text: "Hide details")
    assert_html(html, ".collapse-toggle-closed", text: "Show details")
  end

  def test_title_tracks_closed_text_when_collapsed
    html = render_it(open_text: "Hide details", closed_text: "Show details",
                     collapsed: true)

    assert_html(html, "button[aria-label='Show details']")
  end

  def test_title_tracks_open_text_when_not_collapsed
    html = render_it(open_text: "Hide details", closed_text: "Show details",
                     collapsed: false)

    assert_html(html, "button[aria-label='Hide details']")
  end

  def test_open_text_alone_renders_static_label
    html = render_it(open_text: "Toggle details")

    assert_html(html, "*", text: "Toggle details")
    assert_no_html(html, ".collapse-toggle-open")
    assert_no_html(html, ".collapse-toggle-closed")
  end

  def test_closed_text_alone_renders_static_label
    html = render_it(closed_text: "Toggle details")

    assert_html(html, "*", text: "Toggle details")
    assert_no_html(html, ".collapse-toggle-open")
    assert_no_html(html, ".collapse-toggle-closed")
  end

  def test_no_content_kwargs_defaults_to_stateful_chevron
    html = render_it

    assert_html(html, ".mo-icon-chevron-up")
    assert_html(html, ".mo-icon-chevron-down.active-icon")
  end

  def test_bare_toggle_defaults_title_to_open_when_collapsed
    html = render_it(collapsed: true)

    assert_html(html, "button[aria-label='#{:open.ti}']")
  end

  def test_bare_toggle_defaults_title_to_close_when_not_collapsed
    html = render_it(collapsed: false)

    assert_html(html, "button[aria-label='#{:close.ti}']")
  end

  # fallback_href: needs a navigable element -- delegates to
  # Link::CollapseToggle instead of rendering a <button>.
  def test_fallback_href_delegates_to_link_and_renders_an_anchor
    html = render_it(fallback_href: "/things/new")

    assert_html(html, "a[href='/things/new'][data-toggle='collapse']")
    assert_no_html(html, "button")
  end

  # variant: (this family's color/frame kwarg) still reaches the
  # delegated Link::CollapseToggle, as that component's button: name.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_fallback_href_delegation_forwards_variant_as_button
    html = render_it(fallback_href: "/things/new", variant: :outline)

    assert_html(html, "a.btn.btn-outline-default")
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
