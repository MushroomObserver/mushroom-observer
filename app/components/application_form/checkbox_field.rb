# frozen_string_literal: true

class Components::ApplicationForm < Superform::Rails::Form
  # Bootstrap checkbox field component.
  #
  # **Boolean mode** (no positional options): renders the canonical Rails
  # hidden+checkbox pair wrapped in a single `<div class="checkbox"><label>`.
  # Delegates the input rendering to `Superform::Rails::Components::Checkbox`
  # (boolean branch), so we inherit the hidden-field convention and
  # checked-state computation.
  #
  # **Array mode** (options passed): renders a group of checkboxes for a
  # single multi-valued field via `Superform::Rails::Components::Checkboxes`,
  # wrapping each option in its own `<div class="checkbox"><label>`.
  # The caller must back this with a FormObject attribute that's array-typed
  # (returns `[]` not `nil` when empty) so upstream `Checkbox` picks the
  # array branch — otherwise it'll fall back to boolean rendering per option.
  class CheckboxField < Superform::Rails::Components::Checkbox
    include Phlex::Slotable
    include FieldWithHelp
    include FieldLabelRow

    slot :between
    slot :append
    slot :help

    public :between_slot, :append_slot, :help_slot

    attr_reader :wrapper_options

    # Keys CheckboxField reads from wrapper_options, beyond
    # BASE_WRAPPER_OPTIONS -- label_for/label_position control
    # boolean-mode rendering order, label_row_class targets the inner
    # flex row holding the label + checkbox.
    def self.wrapper_options_keys
      BASE_WRAPPER_OPTIONS + [:label_for, :label_position, :label_row_class]
    end

    def initialize(field, *options, wrapper_options: {}, **attributes)
      # MO convention: array-mode options arrive as Rails-shape
      # `[label, value]` pairs (matching `select_field` and
      # `radio_field`'s positional-choices shape). Flip to
      # Superform-shape `[value, label]` for the underlying
      # `Choices::Mapper` to unpack correctly. Non-pair options
      # (bare values, hashes) pass through unchanged — Mapper handles
      # them itself.
      @options = options.map do |opt|
        opt.is_a?(Array) && opt.size == 2 ? [opt[1], opt[0]] : opt
      end
      @wrapper_options = wrapper_options
      # Upstream 0.7 Checkbox#initialize is (field, index: nil, **attributes).
      super(field, **attributes)
    end

    def view_template(&block)
      if @options.any?
        render_array_mode
      elsif block
        # Block mode: caller drives rendering via `cb.option(value)` for
        # one or more checkboxes inside MO's standard wrapper. Used for
        # matrix-style layouts where one checkbox_field call produces
        # exactly one cell of a larger group. `label_for: nil` because the
        # caller's input id (`field.dom.id + "_" + value`) isn't knowable
        # here — falling through to DOM nesting keeps label clicks working
        # (HTML spec: a <label> with no `for=` toggles its first nested
        # form control).
        render_boolean_with_wrapper(label_for: nil) { yield(self) }
      else
        render_boolean_with_wrapper(label_for: boolean_label_for) do
          render_boolean_inputs
        end
      end
    end

    # Replaces upstream `Superform::Rails::Components::Checkbox`'s
    # boolean-mode rendering so the hidden sidecar gets
    # `autocomplete="off"` (matches Rails' `form.check_box`) -- without
    # it, browsers repopulate the hidden "0" on back-button and
    # clobber a checked box. `checked_value:`/`unchecked_value:`
    # mirror Rails' checked/unchecked positional args, for values
    # like "yes"/"no". `disabled: true` omits the sidecar, since
    # disabled inputs aren't submitted.
    def render_boolean_inputs
      unless disabled?
        input(name: field.dom.name, type: :hidden,
              value: unchecked_value, autocomplete: "off")
      end
      input(type: :checkbox, value: checked_value, **checkbox_attributes)
    end

    def checked_value
      @attributes[:checked_value] || "1"
    end

    def unchecked_value
      @attributes[:unchecked_value] || "0"
    end

    # Strip the custom-value kwargs before splatting into `<input>`
    # (`checked_value`/`unchecked_value` aren't valid HTML attributes).
    # When the caller passes a custom `checked_value`, recompute
    # `checked` via string comparison (Superform's default
    # `field_attributes` uses `field.value` directly, which is correct
    # for the boolean "1"/"0" case but wrong for "yes"/"no" etc.).
    def checkbox_attributes
      attrs = attributes.except(:checked_value, :unchecked_value)
      if @attributes.key?(:checked_value)
        attrs[:checked] = field.value.to_s == checked_value.to_s
      end
      attrs
    end

    def disabled?
      @attributes[:disabled] == true
    end

    # Render a single array-mode checkbox (name="…[]"). Intended for use
    # inside a block passed to `checkbox_field`, when the caller wants
    # one cell of a larger checkbox matrix.
    #
    # `**overrides` lets the caller override any of the input
    # attributes per option — most commonly `checked:` (when the
    # caller has external state for checkedness that doesn't match
    # `model.<assoc>_ids`, e.g. failure-reload showing the user's
    # submitted choices without writing them to the DB) and
    # `disabled:` (per-row permission gates).
    def option(value, **overrides)
      input(
        type: :checkbox,
        id: "#{field.dom.id}_#{value}",
        name: "#{field.dom.name}[]",
        value: value.to_s,
        checked: checked_in_array?(value),
        **@attributes.except(:id, :name, :value, :type, :checked),
        **overrides
      )
      return unless block_given?

      trusted_html(yield)
    end

    private

    # --- Array mode ---

    def render_array_mode
      render(checkboxes_component) do |choice|
        render_checkbox_option(choice)
      end
    end

    def checkboxes_component
      Superform::Rails::Components::Checkboxes.new(
        field, options: @options, **@attributes
      )
    end

    # Emits the array-mode input directly instead of delegating to
    # upstream's `Superform::Rails::Components::Checkbox`: upstream
    # picks its boolean branch when `field.parent` isn't a
    # `Superform::Field` (true here, since the parent is the form
    # root), which renders duplicate bare `dom.id`s and a hidden 0/1
    # pair per option — wrong for an array submission.
    def render_checkbox_option(choice)
      value_str = choice.value.to_s
      input_id = option_input_id(value_str)
      div(class: option_wrap_class) do
        label(for: input_id) do
          input(
            type: :checkbox,
            id: input_id,
            name: "#{field.dom.name}[]",
            value: value_str,
            checked: checked_in_array?(choice.value),
            **@attributes.except(:id, :name, :value, :type, :checked)
          )
          whitespace
          trusted_html(choice.text)
        end
      end
    end

    def option_input_id(value_str)
      "#{field.dom.id}_#{index_for(value_str)}"
    end

    def index_for(value_str)
      value_str.parameterize(separator: "_")
    end

    def checked_in_array?(value)
      field_value = field.value
      return false if field_value.nil?

      field_value = [field_value] unless field_value.is_a?(Array)
      field_value.map(&:to_s).include?(value.to_s)
    end

    # --- Boolean mode wrapper ---

    # The help trigger renders as a sibling of `<label>`, not nested
    # inside it -- a click anywhere inside a checkbox's `<label>`
    # toggles the checkbox itself.
    #
    # Label + help-icon + append sit in an inner flex div, separate
    # from the outer wrapper -- `render_help_after_field`'s
    # block-level help text/Collapsible renders as a sibling below
    # that row, not as a flex item beside it.
    def render_boolean_with_wrapper(label_for: checkbox_id, &checkbox_block)
      div(class: boolean_wrap_class) do
        div(class: label_row_class) do
          label_attrs = label_attributes
          label_attrs = label_attrs.merge(for: label_for) if label_for
          label(**label_attrs) { render_boolean_content(&checkbox_block) }
          render_help_in_label_row
          render(append_slot) if append_slot
        end
        render_help_after_field
      end
    end

    # MO's default render order is checkbox-then-label
    def render_boolean_content
      text = label_text
      if label_position_before?
        if text
          trusted_html(text)
          whitespace
        end
        render_between_slot
        yield
      else
        yield
        render_between_slot
        if text
          whitespace
          trusted_html(text)
        end
      end
    end

    # Use custom ID if provided, otherwise use Superform's generated ID
    def checkbox_id
      @attributes[:id] || field.dom.id
    end

    # Defaults to an explicit `for="<checkbox_id>"` (unchanged
    # behavior), but a caller can pass `label_for: nil` when the
    # checkbox's id isn't guaranteed unique on the page (e.g. content
    # that gets cloned elsewhere in the DOM, like lightGallery's
    # caption snapshot) -- an explicit `for=` pointing at a duplicated
    # id makes browsers' label-click activation ambiguous even though
    # the checkbox is ALSO nested inside this same label, which is a
    # sufficient (and unambiguous) association on its own per the
    # HTML label-activation spec.
    def boolean_label_for
      wrapper_options.fetch(:label_for) { checkbox_id }
    end

    def label_position_before?
      wrapper_options[:label_position] == :before
    end

    # Checkbox labels read as a clickable sentence next to the checkbox
    # itself, not a field prompt -- never gets FieldLabelRow's colon.
    def label_text
      return if wrapper_options[:label] == false

      resolved_label_text
    end

    def boolean_wrap_class
      classes = "checkbox"
      classes += " #{wrapper_options[:wrap_class]}" if wrap_class?
      classes
    end

    # `wrap_class` targets the outer wrapper; this is the inner flex
    # row holding the label + checkbox themselves -- e.g. centering
    # a checkbox in a narrow card footer needs `justify-content-
    # center` here, not on the outer div.
    def label_row_class
      class_names("d-flex align-items-center",
                  wrapper_options[:label_row_class])
    end

    # Array mode has no help block below the row, so its per-option
    # wrapper keeps `d-flex align-items-center` directly -- it centers
    # the checkbox + label text against each other, same reasoning as
    # FieldLabelRow, with no flex-vs-block-help conflict to avoid.
    def option_wrap_class
      "#{boolean_wrap_class} d-flex align-items-center"
    end

    def wrap_class?
      wrapper_options[:wrap_class].present?
    end

    def label_attributes
      attrs = {}
      [:label_class, :label_data, :label_aria].each do |opt|
        next unless wrapper_options[opt]

        attrs[opt.to_s.sub("label_", "").to_sym] = wrapper_options[opt]
      end
      attrs
    end
  end
end
