# frozen_string_literal: true

class Components::ApplicationForm < Superform::Rails::Form
  # Bootstrap file input field component with form-group wrapper and slots.
  #
  # A single-file field gets file-input's type/size validation even
  # with a custom controller -- both actions fire on `change`,
  # file-input's listed first. `multiple: true` skips validation:
  # file-input#validate checks `files[0]` only, which would wrongly
  # clear a multi-file selection over one bad file.
  #
  # @example Default
  #   form.file_field(:image)
  #
  # @example Custom controller, single file (validation still applies)
  #   form.file_field(:upload, controller: "image-attachment",
  #                            action: "change->image-attachment#select")
  #
  # @example Custom controller, multiple files (no validation)
  #   form.file_field(:images, multiple: true,
  #                            controller: "form-images--observation",
  #                            action: "change->form-images--observation" \
  #                                    "#addSelectedFiles")
  class FileField < Superform::Rails::Components::Input
    include Phlex::Slotable
    include FieldLabelRow

    slot :between
    slot :append

    public :between_slot, :append_slot

    attr_reader :wrapper_options

    def initialize(field, wrapper_options: {}, **attributes)
      super(field, **attributes)
      @wrapper_options = wrapper_options
    end

    def view_template
      render_with_wrapper do
        render_file_input_button
      end
    end

    private

    def render_with_wrapper
      div(class: wrapper_class, data: wrapper_data) do
        render_label_row if show_label?
        render_between_block
        yield
        render_filename_display unless custom_controller?
        render(append_slot) if append_slot
      end
    end

    def wrapper_class
      base = "form-group"
      wrap_class = wrapper_options[:wrap_class]
      class_names(base, wrap_class)
    end

    # A custom controller's scope is an ancestor element the caller
    # already set up (e.g. the div wrapping both this field and the
    # gallery/preview it's paired with) -- this wrapper doesn't
    # repeat it, only declares `file-input`'s scope, which belongs
    # here. See the class comment for when that's skipped.
    def wrapper_data
      return {} if skip_validation?

      { controller: "file-input" }
    end

    def skip_validation?
      custom_controller? && attributes[:multiple]
    end

    def show_label?
      wrapper_options[:label] != false
    end

    def render_label_row
      label(for: field.dom.id, class: FieldLabelRow::GAP_TRAILING) { label_text }
    end

    def render_file_input_button
      Button(tag: :span, class: "file-field", name: button_text,
             icon: :upload, show_label: :always) do
        input(**file_input_attributes, type: "file")
      end
    end

    def button_text
      wrapper_options[:button_text] || :select_file.l
    end

    def render_filename_display
      span(data: { file_input_target: "name" }) do
        :no_file_selected.t
      end
    end

    def file_input_attributes
      base_attrs = {
        accept: attributes[:accept] || "image/*",
        multiple: attributes[:multiple]
      }.compact

      base_attrs.
        merge(attributes.except(:accept, :multiple, :controller,
                                :action, :data)).
        merge(data: file_input_data)
    end

    def file_input_data
      return custom_data_attributes(action: attributes[:action]) if
        skip_validation?

      merged_data_attributes
    end

    def custom_controller?
      attributes[:controller].present?
    end

    # file-input's validate action is listed first -- it clears an
    # invalid file before the custom controller's `change` action,
    # next in the same `data-action` list, sees it.
    def merged_data_attributes
      action = [default_action, attributes[:action]].compact.join(" ")
      custom_data_attributes(action: action).merge(validation_data_attrs)
    end

    def custom_data_attributes(action:)
      { action: action }.merge(attributes[:data] || {})
    end

    def default_action
      "change->file-input#validate"
    end

    def validation_data_attrs
      max_size = MO.image_upload_max_size
      max_size_in_mb = (max_size.to_f / 1024 / 1024).round
      {
        file_input_target: "input",
        max_upload_size: max_size,
        max_upload_msg: :validate_image_file_too_big.l(max: max_size_in_mb)
      }
    end
  end
end
