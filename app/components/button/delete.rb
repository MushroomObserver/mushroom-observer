# frozen_string_literal: true

# DELETE button with destroy-action defaults: `action: :destroy`,
# `icon: :delete`, `text-danger` appended to the CSS class, and
# `confirm:` defaulting to `:are_you_sure.l`. Defaults to the standard
# btn frame. Pass `variant: :strip` for a bare icon, `variant: :outline`
# for the outline style.
#
# `confirm: false` turns the confirmation off: what a button inside a
# modal that is the confirmation wants, since a second confirmation
# opens a modal behind the one already on screen.
#
# `danger: false` keeps the label black: for a choice that turns
# something off rather than destroying it.
#
# A variant that paints the button keeps its own colour -- `text-danger`
# is `!important` on a `.btn`, so it would otherwise recolour the label
# of a primary or danger button.
#
# @example default (standard btn-default frame with danger icon)
#   Button(type: :delete, target: @api_key)
#
# @example outline button (common CRUD row usage)
#   Button(type: :delete, target: @api_key,
#                                 variant: :outline)
#
# @example with overrides
#   Button(type: :delete, target: @api_key,
#                                 name: :remove.ti, icon: :remove)
#
# @example bare icon, no btn frame
#   Button(type: :delete, target: @term,
#                                 variant: :strip)
#
# @example labelled, inside a modal that already asks
#   Button(type: :delete, target: path, name: "Turn off",
#                                 icon: nil, confirm: false,
#                                 variant: :primary)
class Components::Button::Delete < Components::Button::CRUDBase
  PAINTED_VARIANTS = [:primary, :danger, :warning, :success, :info].freeze

  def initialize(target:, name: nil, icon: :delete, danger: true,
                 **html_attrs)
    confirm = confirm_text(html_attrs.delete(:confirm))
    html_class = [html_attrs.delete(:class),
                  (danger_class(html_attrs[:variant]) if danger)].
                 compact.join(" ")
    super(target: target,
          name: name || default_name(target),
          method: :delete,
          action: :destroy,
          icon: icon,
          confirm: confirm,
          class: html_class,
          **html_attrs)
  end

  private

  # Callers forward an optional confirm as nil, so only false turns it off.
  def confirm_text(confirm)
    return :are_you_sure.l if confirm.nil?

    confirm || nil
  end

  def danger_class(variant)
    "text-danger" unless PAINTED_VARIANTS.include?(variant)
  end

  def default_name(target)
    if target.is_a?(String) || target.is_a?(Hash)
      :destroy.ti
    else
      :destroy_object.t(type: target.type_tag)
    end
  end
end
