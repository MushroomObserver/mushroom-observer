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
    prop :index_fungorum_conflicts,
         _Array(::IndexFungorum::NameSuggestion::Conflict),
         default: -> { [] }

    def view_template
      super do
        render_approved_rank_field
        render_index_fungorum_conflicts
        render_admin_locked_checkbox if in_admin_mode?

        if !@model.locked || in_admin_mode?
          render_editable_fields
        else
          render_locked_fields
        end

        render_citation_field
        render_misspelling_fields if show_misspelling_fields?
        render_notes_field

        submit(button_text, center: true)
      end
    end

    private

    def render_approved_rank_field
      return unless @approved_rank

      hidden_field("approved_rank", value: @approved_rank)
    end

    # The user's value and Index Fungorum's differ for these fields;
    # the controller applies whichever is chosen.
    def render_index_fungorum_conflicts
      return if @index_fungorum_conflicts.empty?

      Alert(level: :warning) do
        trusted_html(:form_names_index_fungorum_differs.tp)
        @index_fungorum_conflicts.each do |conflict|
          render_index_fungorum_choice(conflict)
        end
      end
    end

    def render_index_fungorum_choice(conflict)
      div(class: "mt-3") do
        strong { index_fungorum_label(conflict.field) }
        radio_field(
          "index_fungorum[#{conflict.field}]",
          ["auto", :form_names_index_fungorum_value.
            l(value: ERB::Util.html_escape(conflict.auto))],
          ["mine", :form_names_entered_value.
            l(value: ERB::Util.html_escape(conflict.mine))],
          value: "auto", wrap_class: "my-1"
        )
      end
    end

    def index_fungorum_label(field)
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

    def render_editable_fields
      Help(content: :form_names_detailed_help.l)

      render_icn_id_field
      render_rank_and_status_fields
      render_text_name_field
      render_author_field
    end

    def render_icn_id_field
      text_field(:icn_id,
                 label: :form_names_icn_id,
                 inline: true,
                 size: 8,
                 wrap_class: "my-3",
                 help: :form_names_identifier_help.l)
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
        render_locked_rank_field
        render_locked_status_field
        render_locked_text_name_field
        render_locked_author_field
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
      Name.all_ranks.reverse.map { |r| [rank_as_string(r), r] }
    end

    def status_options
      # Use strings because Phlex omits value attribute for boolean false
      [[:accepted.ti, "false"], [:deprecated.ti, "true"]]
    end

    def show_misspelling_fields?
      !@misspelling.nil? && (in_admin_mode? || !@model.locked)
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
