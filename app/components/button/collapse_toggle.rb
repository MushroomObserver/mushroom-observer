# frozen_string_literal: true

# `<button>` collapse trigger — same API as `Link::CollapseToggle`
# but emits a `<button type="button">` instead of `<a>`. Use when the
# trigger is a non-navigational action wired to a Stimulus controller
# (e.g. the location-map open/close button).
#
# Pass `fallback_href:` for a trigger that also needs to work with
# JS off -- this delegates to `Link::CollapseToggle` instead, since a
# `<button>` has nothing to navigate to. Every other caller gets a
# native `<button>`, which (unlike `<a role="button">`) is
# Space-key-activatable with no extra JS.
#
# Dispatched via `Components::Button.new(type: :collapse_toggle, ...)`.
#
# @example Map expand/collapse toggle
#   Button(
#     type: :collapse_toggle,
#     target_id: "herbarium_form_map",
#     open_text: :form_observations_hide_map.l,
#     closed_text: :form_observations_open_map.l,
#     collapsed: true,
#     icon: :globe,
#     class: "map-toggle",
#     data: { map_target: "toggleMapBtn",
#             action: "map#toggleMap" }
#   )
class Components::Button::CollapseToggle < Components::Button
  include Components::Button::CollapseContent

  prop :target_id, String
  prop :open_text, _Nilable(String), default: nil
  prop :closed_text, _Nilable(String), default: nil
  prop :collapsed, _Boolean, default: true

  # variant: is this family's name for Link::CollapseToggle's button:
  # -- same color/frame concept, renamed on the Button side of the
  # split (see Button::Get).
  def self.new(**kwargs, &block)
    return super unless kwargs.key?(:fallback_href)

    variant = kwargs.delete(:variant)
    Components::Link::CollapseToggle.new(button: variant, **kwargs, &block)
  end

  # `validate_no_btn_classes!` is called explicitly here since
  # declaring new props on this subclass makes Literal's generated
  # super chain skip Button's own hand-written initialize body (see
  # Button::CRUDBase for the same gotcha).
  #
  # aria-expanded/aria-controls track collapsed:/target_id: -- a
  # caller's aria: keys win except those two.
  def initialize(target_id:, collapsed: true, **opts)
    extra_data  = opts.delete(:data) || {}
    extra_aria  = (opts.delete(:aria) || {}).except(:expanded, :controls)
    opts[:data] = { toggle: "collapse",
                    target: "##{target_id}" }.merge(extra_data)
    opts[:aria] = { expanded: collapsed ? "false" : "true",
                    controls: target_id }.merge(extra_aria)
    validate_no_btn_classes!(opts[:class])
    super
  end

  private

  def merged_class
    class_names(super, "collapsed" => @collapsed)
  end

  def button_content
    collapse_content
  end

  # A bare toggle (no icon:/open_text:/closed_text:/name: -- the
  # stateful default chevron) has no visible text, so it needs a
  # title even when the caller gave none: whichever action is
  # currently available, matching the chevron direction CSS shows for
  # @collapsed's current value (see Components::Button::CollapseContent).
  def effective_title
    @title || toggle_label ||
      (bare_toggle? && (@collapsed ? :open.ti : :close.ti))
  end

  # When both open_text:/closed_text: are given, CSS shows only one
  # at a time, swapped on @collapsed (see _form_elements.scss's
  # .collapse-toggle-open/-closed rule) -- the title/aria-label must
  # track the same state instead of resolving to open_text: via
  # single_label's ||, which ignores @collapsed entirely.
  def toggle_label
    return @collapsed ? @closed_text : @open_text if @open_text && @closed_text

    single_label
  end
end
