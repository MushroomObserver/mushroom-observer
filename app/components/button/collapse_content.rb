# frozen_string_literal: true

# Shared content rendering for collapse-toggle components (included by
# `Button::CollapseToggle` and `Link::CollapseToggle`): an icon pair
# plus a label, both state-swapped via Bootstrap's `.collapsed` class
# on the trigger. `icon:`/`active_icon:` show while expanded/collapsed
# respectively; `open_text:`/`closed_text:` same, for the label. For a
# label shown either way, prefer `name:` (Button's usual label kwarg)
# over passing the same string to both `open_text:` and `closed_text:`;
# one of `open_text:`/`closed_text:` with no `name:` works the same
# way.
#
# None of `icon:`/`name:`/`open_text:`/`closed_text:` given defaults
# to a stateful chevron.
module Components::Button::CollapseContent
  DEFAULT_ICON = :chevron_up
  DEFAULT_ACTIVE_ICON = :chevron_down

  private

  def collapse_content
    if bare_toggle?
      render_collapse_icon(DEFAULT_ICON, @icon_title || :close.ti)
      render_collapse_icon(DEFAULT_ACTIVE_ICON,
                           @active_icon_title || :open.ti, active: true)
    else
      render_collapse_icon(@icon, @icon_title)
      render_collapse_icon(@active_icon, @active_icon_title, active: true)
    end
    render_toggle_text
  end

  def bare_toggle?
    !@icon && !@open_text && !@closed_text && !@name
  end

  def render_toggle_text
    if @open_text && @closed_text
      span(class: text_span_class("collapse-toggle-open")) do
        plain(@open_text)
      end
      span(class: text_span_class("collapse-toggle-closed")) do
        plain(@closed_text)
      end
    elsif single_label
      span(class: text_span_class(nil)) { plain(single_label) }
    end
  end

  def single_label
    @open_text || @closed_text || @name
  end

  def render_collapse_icon(icon, title, active: false)
    return unless icon

    render(Components::Icon.new(
             type: icon,
             class: class_names(@icon_class, ("active-icon" if active)),
             title: title || single_label,
             data: if @tooltip_placement
                     { placement: @tooltip_placement }
                   else
                     {}
                   end
           ))
  end

  # `icon-text-gap` (see Components::IconWithText, _icons.scss) --
  # only needed when an icon glyph precedes the text.
  def text_span_class(base)
    class_names(base, "icon-text-gap" => @icon)
  end
end
