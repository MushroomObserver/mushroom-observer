# frozen_string_literal: true

# Form for creating and editing Name records.
# Rendered by `names/{new,edit}.rb`.
module Views::Controllers::Names
  class Form < ::Components::ApplicationForm
    prop :user, ::User
    prop :name_string, String, default: "" do |value|
      value || ""
    end
    prop :misspelling, _Nilable(_Boolean), default: nil
    prop :correct_spelling, _Nilable(String), default: nil
    prop :approved_rank, _Nilable(String), default: nil
    prop :completion_conflicts,
         _Array(::NameCompletion::Suggestion::Conflict)
    # Whether a new Name's details panel starts open. An existing Name's
    # details are always shown, without a panel.
    prop :details_expanded, _Boolean, default: false

    def view_template
      super do
        render_approved_rank_field
        render_completion_conflicts
        render_name_section

        if @model.new_record?
          render_details_panel
        else
          render_details
        end

        submit(button_text, center: true)
      end
    end

    private

    def editable?
      !@model.locked || in_admin_mode?
    end

    def render_name_section
      if editable?
        render_text_name_field
        render_lookup_help
      else
        render_locked_fields
      end
    end

    def render_lookup_help
      if @model.new_record?
        p(class: "mb-3") { :form_names_name_only_help.l }
      elsif lookup_fills_blanks?
        p(class: "mb-3") { :form_names_leave_blank_help.l }
      end
    end

    def lookup_fills_blanks?
      @model.incomplete? && ::IndexFungorum::NameMatcher.applicable?(@model)
    end

    def render_details_panel
      Panel(id: "name_details", collapsible: true,
            collapse_target: "#name_details_inner",
            expanded: @details_expanded) do |panel|
        panel.with_heading { plain(:form_names_more_details.l) }
        panel.with_body(collapse: true) { render_details }
      end
    end

    def render_details
      render_admin_locked_checkbox if in_admin_mode?
      render_editable_details if editable?
      render_citation_field
      render_misspelling_fields if show_misspelling_fields?
      render_notes_field
    end

    def render_approved_rank_field
      return unless @approved_rank

      hidden_field("approved_rank", value: @approved_rank)
    end

    # The user's value and Index Fungorum's differ for these fields;
    # the controller applies whichever is chosen.
    def render_completion_conflicts
      return if @completion_conflicts.empty?

      Alert(level: :warning) do
        trusted_html(:form_names_index_fungorum_differs.tp(button: button_text))
        @completion_conflicts.each do |conflict|
          render_completion_choice(conflict)
        end
      end
    end

    def render_completion_choice(conflict)
      div(class: "mt-3") do
        strong { completion_label(conflict.field) }
        radio_field(
          "completion[#{conflict.field}]",
          ["auto", :form_names_index_fungorum_value.
            l(value: ERB::Util.html_escape(conflict.auto))],
          ["mine", :form_names_entered_value.
            l(value: ERB::Util.html_escape(conflict.mine))],
          value: "auto", wrap_class: "my-1"
        )
      end
    end

    def completion_label(field)
      { icn_id: :form_names_icn_id.l, author: :authority.ti,
        citation: :citation.ti }[field]
    end

    def button_text
      @model.new_record? ? :create.ti : :save_edits.ti
    end

    def render_admin_locked_checkbox
      checkbox_field(:locked, label: :form_names_locked,
                              wrap_class: "mt-3 mb-3")
    end

    def render_editable_details
      render_rank_and_status_fields
      render_author_field
      render_icn_id_field
    end

    def render_icn_id_field
      text_field(:icn_id,
                 label: :form_names_icn_id,
                 inline: true,
                 size: 8,
                 wrap_class: "my-3")
    end

    def render_rank_and_status_fields
      div(class: "form-inline my-3") do
        select_field(:rank, rank_options,
                     label: :rank.ti,
                     wrap_class: "mr-4",
                     selected: @model.rank)

        select_field(:deprecated, status_options,
                     label: :status.ti,
                     selected: (@model.deprecated || false).to_s)
      end
    end

    def render_text_name_field
      textarea_field(:text_name,
                     label: :form_names_text_name,
                     value: @name_string,
                     rows: 1,
                     help: :form_names_text_name_help.l,
                     help_collapse: true,
                     data: { autofocus: true })
    end

    def render_author_field
      textarea_field(:author,
                     label: :authority.ti,
                     rows: 2,
                     help: :form_names_author_help.l,
                     help_collapse: true)
    end

    def render_locked_fields
      div(class: "mb-3") do
        render_locked_text_name_field
        render_locked_author_field
        render_locked_rank_field
        render_locked_status_field
        Help(content: :show_name_locked.tp)
      end
    end

    def render_locked_rank_field
      read_only_field(:rank,
                      label: :rank.ti,
                      inline: true,
                      wrap_class: "mb-0",
                      text: :"Rank_#{@model.rank.to_s.downcase}".l)
    end

    def render_locked_status_field
      read_only_field(:deprecated,
                      label: :status.ti,
                      inline: true,
                      wrap_class: "mb-0",
                      text: @model.deprecated ? :deprecated.ti : :accepted.ti)
    end

    def render_locked_text_name_field
      read_only_field(:text_name,
                      label: :name.ti,
                      inline: true,
                      wrap_class: "mb-0",
                      text: @name_string,
                      value: @name_string)
    end

    def render_locked_author_field
      read_only_field(:author,
                      label: :authority.ti,
                      inline: true,
                      wrap_class: "mb-0",
                      text: @model.author)
    end

    def render_citation_field
      textarea_field(:citation,
                     label: :citation.ti,
                     rows: 3,
                     help: [:form_names_citation_help.l,
                            :form_names_citation_textilize_note.l].safe_join,
                     help_collapse: true)
    end

    def render_misspelling_fields
      div(class: "form-group") do
        checkbox_field(:misspelling,
                       label: :form_names_misspelling,
                       checked: @misspelling,
                       wrap_class: "form-group")

        autocompleter_field(
          :correct_spelling,
          type: :name,
          value: @correct_spelling,
          label: :form_names_misspelling_it_should_be,
          help: :form_names_misspelling_note.l,
          help_collapse: true
        )
      end
    end

    def render_notes_field
      textarea_field(:notes,
                     label: :form_names_taxonomic_notes,
                     rows: 6,
                     help: :shared_textile_help.l,
                     help_collapse: true) do |f|
        f.with_between do
          div(class: "mark") { :form_names_taxonomic_notes_warning.l }
        end
      end
    end

    def rank_options
      ranks = Name.all_ranks.reverse.map { |r| [rank_as_string(r), r] }
      return ranks unless @model.new_record?

      [[:form_names_rank_from_name.l, ""], *ranks]
    end

    def status_options
      # Use strings because Phlex omits value attribute for boolean false
      [[:accepted.ti, "false"], [:deprecated.ti, "true"]]
    end

    def show_misspelling_fields?
      !@misspelling.nil? && editable?
    end

    def form_action
      if @model.new_record?
        names_path
      else
        name_path(@model)
      end
    end
  end
end
