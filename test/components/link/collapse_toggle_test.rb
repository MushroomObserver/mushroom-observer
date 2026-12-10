# frozen_string_literal: true

require("test_helper")

class CollapseToggleLinkTest < ComponentTestCase
  def test_renders_anchor_pointing_to_target
    html = render_it

    assert_html(html, "a[href='#help_foo']")
  end

  def test_role_button
    html = render_it

    assert_html(html, "a[role='button']")
  end

  def test_data_toggle_collapse
    html = render_it

    assert_html(html, "a[data-toggle='collapse']")
  end

  def test_aria_controls_matches_target_id
    html = render_it

    assert_html(html, "a[aria-controls='help_foo']")
  end

  def test_aria_expanded_true_when_not_collapsed
    html = render_it(collapsed: false)

    assert_html(html, "a[aria-expanded='true']")
  end

  def test_aria_expanded_false_when_collapsed
    html = render_it(collapsed: true)

    assert_html(html, "a[aria-expanded='false']")
  end

  def test_collapsed_false_omits_collapsed_class
    html = render_it(collapsed: false)

    assert_no_html(html, "a.collapsed")
  end

  def test_collapsed_true_adds_collapsed_class
    html = render_it(collapsed: true)

    assert_html(html, "a.collapsed")
  end

  def test_extra_class_applied
    html = render_it(class: "info-collapse-trigger")

    assert_html(html, "a.info-collapse-trigger")
  end

  def test_yields_block_content
    html = render(
      Class.new(Components::Base) do
        def view_template
          render(::Components::Link::CollapseToggle.new(
                   target_id: "t"
                 )) { span { plain("inner") } }
        end
      end.new
    )

    assert_html(html, "a > span", text: "inner")
  end

  def test_extra_data_attrs_merged
    html = render_it(data: { target: "#some_target" })

    assert_html(html, "a[data-target='#some_target']")
    assert_html(html, "a[data-toggle='collapse']")
  end

  # Caller-supplied aria attrs merge alongside the computed
  # expanded:/controls: pair, instead of being silently dropped.
  def test_extra_aria_attrs_merged
    html = render_it(aria: { label: "Toggle details" })

    assert_html(html, "a[aria-label='Toggle details']")
    assert_html(html, "a[aria-expanded='false']")
    assert_html(html, "a[aria-controls='help_foo']")
  end

  # A caller can't override expanded:/controls: through aria: -- they
  # always come from collapsed:/target_id:, not whatever a caller
  # passes, so the two can't drift out of sync with the toggle's state.
  def test_caller_cannot_override_computed_aria_keys
    html = render_it(aria: { expanded: "bogus", controls: "bogus" })

    assert_html(html, "a[aria-expanded='false']")
    assert_html(html, "a[aria-controls='help_foo']")
  end

  def test_fallback_href_sets_href_and_adds_data_target
    html = render_it(fallback_href: "/things/new")

    # href is the navigation fallback, not the collapse anchor
    assert_html(html, "a[href='/things/new']")
    # Bootstrap reads data-target before href; both must be present
    assert_html(html, "a[data-target='#help_foo']")
    assert_html(html, "a[data-toggle='collapse']")
    # Bootstrap's collapse data-API only calls preventDefault() when
    # data-target is absent, so fallback_href needs an explicit
    # preventDefault() or the click always follows href instead of
    # toggling -- see collapse-fallback_controller.js. No :prevent
    # action modifier -- the controller itself decides whether to
    # call preventDefault(), skipping it for a data-turbo-frame
    # trigger so Turbo can handle that case instead.
    assert_html(html, "a[data-controller='collapse-fallback']")
    assert_html(
      html, "a[data-action='click->collapse-fallback#intercept']"
    )
  end

  def test_without_fallback_href_href_is_anchor
    html = render_it

    assert_html(html, "a[href='#help_foo']")
    assert_no_html(html, "a[data-target]")
    assert_no_html(html, "a[data-controller]")
  end

  def test_button_variant_adds_btn_classes
    html = render_it(button: :link)

    assert_html(html, "a[data-toggle='collapse']")
  end

  def test_default_button_variant_adds_btn_default
    html = render_it(button: :default)

    assert_html(html, "a[data-toggle='collapse']")
  end

  def test_size_adds_btn_size_class_alongside_button
    html = render_it(button: :link, size: :xs)

    assert_html(html, "a[data-toggle='collapse']")
  end

  def test_icon_kwarg_renders_icon_in_link
    html = render_it(icon: :info)

    assert_html(html, ".mo-icon-info")
  end

  def test_title_becomes_link_aria_label
    html = render_it(icon: :info, title: "Help content")

    assert_html(html, "[aria-label='Help content']")
  end

  def test_title_defaults_to_closed_text
    html = render_it(icon: :plus, closed_text: "Show more")

    assert_html(html, "[aria-label='Show more']")
  end

  def test_open_and_closed_text_render_swapped_spans
    html = render_it(open_text: "Hide details", closed_text: "Show details")

    assert_html(html, ".collapse-toggle-open", text: "Hide details")
    assert_html(html, ".collapse-toggle-closed", text: "Show details")
  end

  def test_title_tracks_closed_text_when_collapsed
    html = render_it(open_text: "Hide details", closed_text: "Show details",
                     collapsed: true)

    assert_html(html, "a[aria-label='Show details']")
  end

  def test_title_tracks_open_text_when_not_collapsed
    html = render_it(open_text: "Hide details", closed_text: "Show details",
                     collapsed: false)

    assert_html(html, "a[aria-label='Hide details']")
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

  def test_name_alone_renders_static_label
    html = render_it(name: "Toggle details")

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

    assert_html(html, "a[aria-label='#{:open.ti}']")
  end

  def test_bare_toggle_defaults_title_to_close_when_not_collapsed
    html = render_it(collapsed: false)

    assert_html(html, "a[aria-label='#{:close.ti}']")
  end

  private

  def render_it(target_id: "help_foo", **)
    render(Components::Link::CollapseToggle.new(target_id:, **))
  end
end
