# frozen_string_literal: true

# Read-only field component for Superform.
# Renders a label + static text display + hidden input field.
#
# This is used when you want to show the user what value is being submitted
# but prevent them from editing it.
#
# @example Basic usage
#   field(:user_id).read_only(
#     wrapper_options: { label: "User", value: "John Doe" }
#   )
class Components::ApplicationForm < Superform::Rails::Form
  class ReadOnlyField < Phlex::HTML
    include Phlex::Slotable
    include FieldWithHelp
    include FieldLabelRow
    include FieldWrapperRendering

    slot :help

    public :help_slot

    attr_reader :wrapper_options, :field, :attributes

    # value:/text: are specific to ReadOnlyField -- the displayed text.
    def self.wrapper_options_keys
      BASE_WRAPPER_OPTIONS + [:value, :text]
    end

    def initialize(field, wrapper_options: {}, **attributes)
      super()
      @field = field
      @attributes = attributes
      @wrapper_options = wrapper_options
    end

    def view_template
      render_with_wrapper do
        p(class: "form-control-static") { display_text }
        input(**field_attributes)
      end
    end

    private

    def display_text
      @wrapper_options[:value] || @wrapper_options[:text] || ""
    end

    def field_attributes
      {
        type: "hidden",
        name: field.dom.name,
        id: field.dom.id,
        value: field.value
      }.merge(@attributes)
    end
  end
end
