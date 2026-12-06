# frozen_string_literal: true

# Bootstrap collapse-trigger `<a>`. Renders an `href="#target_id"`
# link with `data-toggle="collapse"` and the matching ARIA attrs.
# The default `collapsed: true` adds the `.collapsed` class (Bootstrap uses
# this to flip chevron icons via CSS when the pane is hidden). Pass
# `collapsed: false` when the target pane starts open (e.g. a cancel button
# shown inside an already-expanded accordion pane).
#
# Accepts `icon:`, `icon_title:`, `name:`, `open_text:`, `closed_text:`
# kwargs for content when no block is given -- see
# `Components::Button::CollapseContent` for how they combine. The
# icon title defaults to the toggle text when not explicitly supplied.
#
# When the trigger also needs a navigation fallback for no-JS (e.g. a
# "+ New" link that opens an inline form with JS but falls back to
# the standalone create page without), pass `fallback_href:`. The
# component uses that URL as `href` and adds `data-target` explicitly
# so Bootstrap still finds the collapse pane (Bootstrap reads
# `data-target` before `href`).
#
# Pass `button:` for Bootstrap button styling (e.g. `:link`,
# `:outline`) and `size:` for size modifiers (e.g. `:xs`, `:sm`).
#
# @example icon kwarg toggle (starts closed)
#   render(Components::Link::CollapseToggle.new(
#     target_id: "contribution_legend_body",
#     icon: :info_circle,
#     button: :link,
#     size: :xs
#   ))
#
# @example icon + closed text with no-JS fallback (starts closed)
#   render(Components::Link::CollapseToggle.new(
#     target_id: "new_form_container",
#     fallback_href: new_thing_path,
#     closed_text: :create.ti
#   ))
#
# @example block form (block wins over kwargs)
#   render(Components::Link::CollapseToggle.new(
#     target_id: "sub_rows_42", class: "panel-collapse-trigger",
#     collapsed: true
#   )) { render(Components::Icon.new(type: :chevron_down)) }
class Components::Link::CollapseToggle < Components::Link
  include Components::Button::CollapseContent
  include Components::CollapseAnchorAttributes

  prop :target_id, String
  prop :collapsed, _Boolean, default: true
  prop :fallback_href, _Nilable(String), default: nil
  prop :size, _Nilable(_Union(*Components::Button::SIZES)), default: nil
  prop :icon, _Nilable(_Union(*Components::Button::ICONS)), default: nil
  prop :icon_class, _Nilable(String), default: nil
  prop :icon_title, _Nilable(String), default: nil
  prop :active_icon, _Nilable(_Union(*Components::Button::ICONS)),
       default: nil
  prop :active_icon_title, _Nilable(String), default: nil
  prop :tooltip_placement, _Nilable(_Union(:top, :bottom, :left, :right)),
       default: nil
  prop :name, _Nilable(String), default: nil
  prop :open_text, _Nilable(String), default: nil
  prop :closed_text, _Nilable(String), default: nil
  prop :attributes, _Hash(Symbol, _Any?), :**

  def initialize(target_id:, collapsed: true, fallback_href: nil,
                 size: nil, **opts)
    icon              = opts.delete(:icon)
    icon_class        = opts.delete(:icon_class)
    icon_title        = opts.delete(:icon_title)
    active_icon       = opts.delete(:active_icon)
    active_icon_title = opts.delete(:active_icon_title)
    tooltip_placement = opts.delete(:tooltip_placement)
    name        = opts.delete(:name)
    open_text   = opts.delete(:open_text)
    closed_text = opts.delete(:closed_text)
    button      = opts.delete(:button)
    super(target_id: target_id, collapsed: collapsed,
          fallback_href: fallback_href, size: size, icon: icon,
          icon_class: icon_class, icon_title: icon_title,
          active_icon: active_icon, active_icon_title: active_icon_title,
          tooltip_placement: tooltip_placement, name: name,
          open_text: open_text, closed_text: closed_text,
          button: button, **opts)
  end

  def view_template(&block)
    a(href: link_href, role: "button",
      **mix({ class: toggle_class }, @attributes.except(:data, :aria)),
      data: { toggle: "collapse", **collapse_data },
      aria: collapse_aria) do
      block ? yield : collapse_content
    end
  end

  private

  def toggle_class
    class_names(btn_styling, size_class, "collapsed" => @collapsed)
  end

  def size_class
    Components::Button::Styling.size_class(@size)
  end
end
