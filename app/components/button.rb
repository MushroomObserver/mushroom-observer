# frozen_string_literal: true

# Renders a styled button or button-like element. The default tag is
# `<button type="button">` (Stimulus actions, modal triggers). Pass
# `tag: :a` for link-shaped buttons, or `tag: :span` for non-interactive
# btn-group members (disabled pills, active-state pills). For server
# mutations needing CSRF, use `Components::Button::CRUDBase`. For form
# submits, use `Components::Button::Submit`.
#
# Button styling is shared with `Components::Button::CRUDBase` via the
# `Components::Button::Styling` concern.
#
# @example Stimulus action button
#   Button(
#     name: :cancel.ti,
#     data: { action: "confirm-modal#cancel" }
#   )
#
# @example Danger variant
#   Button(
#     name: :ok.ti,
#     variant: :danger,
#     data: { action: "confirm-modal#confirm",
#             confirm_modal_target: "confirmButton" }
#   )
#
# @example Icon-only (sr-only label)
#   Button(name: :remove.ti, icon: :x, variant: :strip)
#
# @example Rich content via block (name: optional)
#   Button(
#     data: { action: "form-images--exif#transfer:prevent" }
#   ) do
#     span(class: "when-enabled") { :enabled.l }
#     span(class: "when-disabled") { :disabled.l }
#   end
#
class Components::Button < Components::Base
  include Components::Button::Styling

  ALLOWED_TAGS = [:button, :a, :span, :label].freeze

  # Single dispatch table mapping type: → subclass constant name.
  # Every Button shape is identified by a single `type:` kwarg.
  # The kwarg is stripped before the subclass call so subclasses
  # don't need to declare it.
  DISPATCH = {
    # HTTP-method buttons
    post: :Post, put: :Put, patch: :Patch,
    delete: :Delete, get: :Get,
    # Semantic GET shortcuts (icon + action presets)
    edit: :Edit, new: :New, add: :Add, download: :Download,
    project: :Project,
    # Behavioral subclasses
    submit: :Submit, external: :External,
    modal: :ModalToggle, collapse_toggle: :CollapseToggle
  }.freeze

  # Single-entry-point dispatcher. Pass `type:` to route to the
  # matching subclass. Omit for a plain `<button type="button">`.
  #
  #   Components::Button.new(type: :post,     name: "Join",   target: url)
  #   Components::Button.new(type: :put,      name: "Save",   target: url)
  #   Components::Button.new(type: :patch,    name: "Update", target: url)
  #   Components::Button.new(type: :delete,   target: @obj)
  #   Components::Button.new(type: :get,      name: "Show",   target: url)
  #   Components::Button.new(type: :edit,     target: @herbarium)
  #   Components::Button.new(type: :new,      target: path,
  #                          name: :new_object.t(type: :herbarium))
  #   Components::Button.new(type: :add,      target: path)
  #   Components::Button.new(type: :add,      target: path,
  #                          modal_id: "trust_settings")
  #   Components::Button.new(type: :download, target: path)
  #   Components::Button.new(type: :project,  name: ..., target: ...)
  #   Components::Button.new(type: :submit,   name: "Go")
  #   Components::Button.new(type: :external, url: url, name: "BLAST")
  #   Components::Button.new(type: :modal,    name: "Settings",
  #                          target: path, modal_id: "trust_settings")
  #   Components::Button.new(type: :collapse_toggle,
  #                          target_id: "map_div",
  #                          open_text: "Close", closed_text: "Open",
  #                          collapsed: true, icon: :globe)
  #   Components::Button.new(name: "Cancel", data: { dismiss: "modal" })
  #     # for a Modal's footer Cancel button, prefer
  #     # Components::Modal::CloseButton instead of hand-rolling this
  def self.new(**kwargs, &block)
    type_sym = kwargs[:type]&.to_sym
    if (klass_name = DISPATCH[type_sym])
      kwargs.delete(:type)
      return const_get(klass_name).new(**kwargs, &block)
    end

    if kwargs.key?(:type)
      raise(ArgumentError.new(
              "Unknown type: #{kwargs[:type].inspect}. " \
              "Valid types: #{DISPATCH.keys.join(", ")}. " \
              "Omit type: for a plain <button type=\"button\">."
            ))
    end

    super
  end

  include Components::Button::Content

  VARIANTS = [*Components::Button::Styling::BTN_VARIANTS.keys,
              :default, :strip].freeze
  SIZES = Components::Button::Styling::BTN_SIZES.keys.freeze

  ICONS = Components::Icon::GLYPHS.to_a.freeze

  prop :name, _Nilable(String), default: nil
  # Tooltip text for the button itself -- an icon rendered inside a
  # button is decorative and does not carry a separate title.
  # Bootstrap's tooltip init moves `title`'s text into
  # `data-original-title` and blanks `title`, so the
  # button also gets an `aria-label` carrying the same text --
  # tooltip init doesn't touch that attribute, so it stays the
  # button's accessible name (and what Capybara's button finder
  # matches on) regardless of tooltip state.
  prop :title, _Nilable(String), default: nil
  prop :variant, _Nilable(_Union(*VARIANTS)), default: nil
  prop :size, _Nilable(_Union(*SIZES)), default: nil
  prop :icon, _Nilable(_Union(*ICONS)), default: nil
  prop :icon_class, _Nilable(String), default: nil
  prop :icon_position, _Union(:before, :after), default: :before
  # Arrow direction for the button's tooltip (see title: above) -- an
  # icon rendered inside a button is decorative and does not carry a
  # separate title/tooltip.
  prop :tooltip_placement, _Nilable(_Union(:top, :bottom, :left, :right)),
       default: nil
  prop :active_icon, _Nilable(_Union(*ICONS)), default: nil
  prop :active_content, _Nilable(String), default: nil
  prop :show_label, _Union(:hidden, :responsive, :always), default: :hidden
  prop :tag, _Union(*ALLOWED_TAGS), default: :button
  prop :type, _Union(String, Symbol), default: :button
  # By default a block replaces button_content (name:/icon:) rather
  # than joining it -- see FileField's upload button for the one
  # caller that needs both, e.g. a visible label plus a hidden
  # <input type="file">.
  prop :append_block, _Boolean, default: false
  prop :attributes, _Hash(Symbol, _Any?), :**

  def initialize(name: nil, variant: nil, size: nil, icon: nil, **html_attrs)
    tag = html_attrs.delete(:tag) || :button
    type = html_attrs.delete(:type) || :button
    append_block = html_attrs.delete(:append_block) || false
    icon_opts = extract_icon_opts(html_attrs)
    onclick = html_attrs.delete(:onclick)
    # Phlex blocks `onclick` by name; wrap in SafeValue to opt in.
    html_attrs[:onclick] = Phlex::SGML::SafeValue.new(onclick) if onclick
    validate_no_btn_classes!(html_attrs[:class])
    super(name: name, variant: variant, size: size, icon: icon, tag: tag,
          type: type, append_block: append_block, **icon_opts, **html_attrs)
  end

  def view_template(&block)
    raise(ArgumentError.new("tag must be one of #{ALLOWED_TAGS}")) unless
      ALLOWED_TAGS.include?(@tag)

    attrs = { class: merged_class, **extra_attrs }
    attrs[:type] = @type if @tag == :button
    send(@tag, **attrs) do
      if @append_block
        button_content
        yield if block
      elsif block
        yield
      else
        button_content
      end
    end
  end

  private

  def extract_icon_opts(html_attrs)
    {
      icon_class: html_attrs.delete(:icon_class),
      icon_position: html_attrs.delete(:icon_position) || :before,
      tooltip_placement: html_attrs.delete(:tooltip_placement),
      active_icon: html_attrs.delete(:active_icon),
      active_content: html_attrs.delete(:active_content),
      show_label: html_attrs.delete(:show_label) || :hidden
    }
  end

  def btn_styling
    return nil if @variant == :strip

    class_names("btn", btn_class(@variant))
  end

  def merged_class
    class_names(stateful_class, icon_wrapper_class, btn_styling,
                size_class(@size), @attributes[:class])
  end

  def extra_attrs
    attrs = @attributes.except(:class)
    title = effective_title
    return attrs unless title

    tooltip_data = { tooltip_target: "tip" }
    tooltip_data[:placement] = @tooltip_placement if @tooltip_placement
    attrs.merge(
      title: title,
      aria: { label: title }.merge(attrs[:aria] || {}),
      data: tooltip_data.merge(attrs[:data] || {})
    )
  end

  # Overridden by Button::CollapseToggle to fall back to a title when
  # the caller gave none and the toggle has no visible text (the bare
  # stateful-chevron shape).
  def effective_title
    @title
  end
end
