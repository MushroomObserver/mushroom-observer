# frozen_string_literal: true

class Components::ApplicationForm < Superform::Rails::Form
  # Bootstrap date field component with three selects (year, month, day).
  # Compatible with Rails date_select parameter format.
  #
  # @example
  #   field(:when).date(wrapper_options: { label: "Date" })
  #
  class DateField < Phlex::HTML
    include Phlex::Rails::Helpers::ClassNames
    include Phlex::Slotable
    include FieldWithHelp
    include FieldLabelRow

    slot :between
    slot :append
    slot :help

    public :between_slot, :append_slot, :help_slot

    attr_reader :field, :attributes, :wrapper_options

    def initialize(field, wrapper_options: {}, **attributes)
      super()
      @field = field
      @attributes = attributes
      @wrapper_options = wrapper_options
    end

    def view_template
      render_with_wrapper do
        render_date_selects
      end
    end

    private

    def render_with_wrapper
      wrap_class = wrapper_options[:wrap_class]

      div(class: form_group_class(wrap_class)) do
        render_label_row(label_text, false) if show_label?
        render_between_block
        yield
        render_help_after_field
        render(append_slot) if append_slot
      end
    end

    def show_label?
      wrapper_options[:label] != false
    end

    def form_group_class(wrap_class)
      classes = "form-group"
      classes += " form-inline" if wrapper_options[:inline]
      classes += " #{wrap_class}" if wrap_class.present?
      classes
    end

    def render_date_selects
      # Wrapper carries the form-field id so a `<label for="…">` click
      # focuses the day select first. `d-inline-block` keeps the
      # selects on the same line as the label when `inline: true`.
      classes = "form-inline date-selects"
      classes += " d-inline-block" if wrapper_options[:inline]
      div(class: classes, id: field_id) do
        if year_only?
          render_fixed_day_and_month
        else
          render_day_select
          render_month_select
        end
        render_year_input
      end
    end

    # A caller that only cares about the year (a copyright date, not
    # a capture date) still submits the full `when(1i/2i/3i)` triple
    # -- day/month just stop being user-editable and always submit 1,
    # so every other reader of this field (param parsing, JS that
    # scans for `[id$="when_Ni"]`) keeps working unchanged.
    def year_only?
      wrapper_options[:year_only]
    end

    def render_fixed_day_and_month
      input(type: "hidden", name: date_param_name("3i"), id: "#{field_id}_3i",
            value: 1)
      input(type: "hidden", name: date_param_name("2i"), id: "#{field_id}_2i",
            value: 1)
    end

    def render_year_input
      input(type: "text",
            name: date_param_name("1i"),
            id: "#{field_id}_1i",
            class: "form-control",
            size: 4,
            value: current_year)
    end

    def render_month_select
      select(name: date_param_name("2i"),
             class: class_names("form-control", FieldLabelRow::GAP_TRAILING),
             id: "#{field_id}_2i") do
        month_options.each do |num, name|
          option(value: num, selected: num == current_month) { name }
        end
      end
    end

    def render_day_select
      select(name: date_param_name("3i"),
             class: class_names("form-control", FieldLabelRow::GAP_TRAILING),
             id: "#{field_id}_3i") do
        day_options.each do |day|
          option(value: day, selected: day == current_day) { day }
        end
      end
    end

    def date_param_name(suffix)
      # Rails expects: observation[when(1i)], observation[when(2i)], etc.
      field.dom.name.sub(/\]$/, "(#{suffix})]").to_s
    end

    def field_id
      field.dom.id
    end

    def current_date
      # Check for explicitly passed value first, then fall back to field.value
      @current_date ||= attributes[:value] || field.value || Time.zone.today
    end

    def current_year
      current_date.year
    end

    def current_month
      current_date.month
    end

    def current_day
      current_date.day
    end

    def month_options
      (1..12).map { |m| [m, Date::MONTHNAMES[m]] }
    end

    def day_options
      (1..31).to_a
    end
  end
end
