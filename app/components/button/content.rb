# frozen_string_literal: true

# Shared `button_content` for icon+text rendering used by both
# `Components::Button` and `Components::Link`. Delegates the actual
# icon/text markup to `Components::IconWithText`.
#
# When `@icon` is set:
#   - icon renders before the text, unless `@icon_position` is
#     `:after`; the button/link itself is already a flex container
#     (`.btn:has(.mo-icon)` in `_icons.scss`, or `icon_wrapper_class`'s
#     `inline-flex-center` for non-`.btn` triggers), so `icon_wrapper_
#     class` also adds `gap-2` there -- the gap doesn't depend on
#     which element comes second, and there's no separate wrapper
#     element around icon+text
#   - text (`@name`) renders in `span.sr-only` by default; in
#     `span.d-none.d-md-inline` when `@show_label` is `:responsive`
#     (visible at md+ breakpoints, hidden below — for nav buttons
#     that show an icon on mobile and icon+text on wider screens);
#     or visible at every breakpoint when `@show_label` is `:always`
#     (a full-width heading with no space pressure to hide the text
#     behind)
#   - `@tooltip_placement` (`:top`/`:bottom`/`:left`/`:right`), if set,
#     becomes the icon's Bootstrap tooltip arrow direction
# When only `@name` is set: plain text, no span wrapper.
module Components::Button::Content
  include Components::IconWithText

  private

  def button_content
    if @icon
      render_icon_with_text(
        @icon, @name, show_label: @show_label,
                      icon_opts: { class: @icon_class, title: @icon_title,
                                   position: @icon_position,
                                   placement: @tooltip_placement },
                      active: { icon: @active_icon, content: @active_content }
      )
    elsif @name
      trusted_or_plain(@name)
    end
  end

  # `.stateful-link` keys `_icons.scss`'s active/collapsed swap rule --
  # only added when a swap pair exists, shared by Button's and
  # Link::Get's `merged_class`.
  def stateful_class
    "stateful-link" if @active_icon && @active_content
  end

  # `inline-flex-center` is skipped when `btn_styling` is present --
  # `.btn:has(.mo-icon)` already flex-centers those (`_icons.scss`).
  # `gap-2` applies either way, whenever there's a visible icon+text
  # pair to space apart.
  def icon_wrapper_class
    return nil unless @icon

    class_names(("inline-flex-center" if btn_styling.blank?),
                ("gap-2" if @name))
  end
end
