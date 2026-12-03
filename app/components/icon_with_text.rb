# frozen_string_literal: true

# Shared "icon + optional text" rendering — the icon glyph plus a
# text `<span>` whose visibility depends on `show_label:`: `:hidden`
# is `.sr-only` (default), `:responsive` is hidden below `md`,
# visible at `md`+ (for a cramped inline control that can spare the
# label only once there's room), `:always` is visible at every
# breakpoint (for a full-width heading with no space pressure to
# hide behind).
# Included by `Components::Button::Content`, in turn included
# by both `Components::Button` and `Components::Link` (the `Link::Get`
# family) -- so both get the optional active-icon/active-label swap
# below for free.
#
# `render_icon_with_text` renders icon-then-text by default
# (`icon_position: :after` reverses it), with no wrapper element --
# the button/link rendering them is already a flex container (see
# `Components::Button::Content#icon_wrapper_class`), so the gap
# between icon and text is a class on that outer element, not a
# padding class on whichever one happens to come second. Passing
# `active_icon:`/`active_content:` additionally renders a second
# icon/text pair (marked `.active-icon`/`.active-label`), for a
# target whose appearance swaps based on state (e.g. a bookmark/
# subscribe toggle) -- CSS keys visibility off a `.active`/`.collapsed`
# class on the trigger element (see `_icons.scss`'s `.stateful-link`
# rule).
module Components::IconWithText
  RESPONSIVE_TEXT_CLASSES = "d-none d-md-inline"

  private

  # `render(...)`, not Kit syntax -- this module is included at varying
  # nesting depths (Components::Button::Content, itself included by
  # deeply-nested dispatched subclasses like Components::Button::Edit),
  # and Kit syntax's bare `Icon(...)` isn't reliably available that far
  # down the chain.
  def render_icon_glyph(icon, html_class: nil, title: nil, placement: nil)
    render(Components::Icon.new(type: icon, class: html_class, title: title,
                                data: if placement
                                        { placement: placement }
                                      else
                                        {}
                                      end))
  end

  def render_icon_text(content, show_label:, extra_class: nil)
    return unless content

    classes = class_names(text_visibility_class(show_label), extra_class)
    span(class: classes) { trusted_or_plain(content) }
  end

  def text_visibility_class(show_label)
    case show_label
    when :responsive then RESPONSIVE_TEXT_CLASSES
    when :always then nil
    else "sr-only"
    end
  end

  def render_icon_with_text(icon, content, show_label:, icon_opts: {},
                            active: {})
    render_icon_text_pair(icon, content, show_label, icon_opts)
    return unless active[:icon] && active[:content]

    render_icon_glyph(active[:icon],
                      html_class: class_names(icon_opts[:class],
                                              "active-icon"))
    render_icon_text(active[:content], show_label: show_label,
                                       extra_class: "active-label")
  end

  def render_icon_text_pair(icon, content, show_label, icon_opts)
    after = icon_opts[:position] == :after
    render_icon_text(content, show_label: show_label) if after
    render_icon_glyph(icon, html_class: icon_opts[:class],
                            title: icon_opts[:title],
                            placement: icon_opts[:placement])
    render_icon_text(content, show_label: show_label) unless after
  end

  # Content can be a textile-rendered safe-buffer string (e.g. a
  # name's display_name). `plain` would re-escape it; `trusted_html`
  # emits it as-is. Plain Strings go through `plain` so user-typed
  # text is escaped normally.
  def trusted_or_plain(text)
    if text.is_a?(ActiveSupport::SafeBuffer)
      trusted_html(text)
    else
      plain(text)
    end
  end
end
