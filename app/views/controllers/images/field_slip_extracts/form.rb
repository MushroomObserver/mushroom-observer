# frozen_string_literal: true

# Review form for a machine-read field slip: one row per field the
# model read, showing what it read next to what the observation already
# holds, with a tick box deciding whether to apply it. Ticking defaults
# live in `FormObject::FieldSlipReview::Row`.
module Views::Controllers::Images::FieldSlipExtracts
  class Form < ::Components::ApplicationForm
    prop :image, ::Image
    prop :extract, ::FieldSlipExtract
    # `approved_name` is set only on the confirmation round-trip: it is
    # the name the reviewer is being asked to create, and carrying it
    # back on the form action is what turns the resubmit into approval.
    prop :approved_name, _Nilable(String), default: nil

    # The resolver's feedback for an unrecognized or ambiguous ID, set
    # on the confirmation round-trip. Rendered inside this form (beside
    # the ID field) so a radio choice submits with the Save button --
    # rendered outside the form, the choice is dropped on submit.
    prop :name_feedback, _Nilable(Hash), default: nil

    # Set when the page was opened from a Slip Review list, which adds
    # "Save and next" and carries the list's Project and page along.
    prop :context, _Nilable(::FieldSlip::ReviewContext), default: nil

    # The review IS Superform's model object, so it goes to `super`
    # rather than a separate prop -- `model` reaches it everywhere below.
    def initialize(image:, extract:, review:, approved_name: nil, **attrs)
      super(review, image: image, extract: extract,
                    approved_name: approved_name, method: :patch, **attrs)
    end

    def view_template
      super do
        render_table
        render_location_section
        render_name_section
        render_submits
      end
    end

    def form_action
      path = image_field_slip_extract_path(@image.id)
      return path if @approved_name.blank?

      "#{path}?#{{ approved_name: @approved_name }.to_query}"
    end

    private

    def render_submits
      submit(:field_slip_extract_save.l)
      return unless @context&.from_list?

      hidden_field("review", value: @context.project.id)
      hidden_field("page", value: @context.page) if @context.page
      whitespace
      submit(:field_slip_review_save_and_next.l, name: "next")
    end

    def render_table
      return render_no_data_message if model.rows_to_show.empty?

      render_data_table
    end

    def render_data_table
      Table(model.rows_to_show, align_middle: true) do |t|
        t.column(:field_slip_extract_field.l)
        t.column(:field_slip_extract_read.l)
        t.column(:field_slip_extract_current.l)
        t.column(:field_slip_extract_use.l)
        t.row { |row| render_row(row) }
      end
    end

    # The template-mismatch case already gets a banner above the form
    # (`Edit#render_template_mismatch`) -- this is for every other
    # reason a reading came back blank (an illegible photo, say).
    def render_no_data_message
      return if @extract.template_mismatch?

      Alert(level: :warning) { plain(:field_slip_extract_no_data.l) }
    end

    def render_row(row)
      tr do
        td { plain(row.field) }
        td { render_extracted_cell(row) }
        td { render_current_cell(row) }
        td { render_use_cell(row) }
      end
    end

    # Editable: the model's reading is a starting point, and a reviewer
    # correcting it is the whole point of the step.
    def render_extracted_cell(row)
      if row.editable && !row.matches?
        render_extracted_input(row)
      else
        plain(row.extracted.to_s)
      end
      render_inat_flag(row)
      render_suggestion_source(row)
      render_confidence(row)
    end

    def suggestion_note(row)
      tag = if row.default_use?
              :field_slip_extract_inat_suggested_ticked
            else
              :field_slip_extract_inat_suggested
            end
      tag.l(field: row.suggested_from)
    end

    def render_suggestion_source(row)
      return unless row.suggested_from

      div do
        small do
          plain(suggestion_note(row))
        end
      end
    end

    # A single-line input silently drops this value's newlines on
    # save -- a textarea keeps them.
    def render_extracted_input(row)
      return render_person_input(row) if row.person_row?

      value = row.extracted.to_s
      unless value.include?("\n")
        return text_field("value[#{row.field}]", value: value, label: false)
      end

      textarea_field("value[#{row.field}]", value: value, label: false,
                                            rows: value.count("\n") + 1)
    end

    # Collector and ID By suggest Participants, the review list's
    # Project's first.
    def render_person_input(row)
      project_id = @context&.project&.id
      autocompleter_field("value[#{row.field}]",
                          type: :participant, value: row.extracted.to_s,
                          label: false,
                          controller_data: { project_id: }.compact)
    end

    # A value holding an iNaturalist observation id ticks itself and
    # gets stored as a link. Visible and overridable rather than
    # silent, since the box is free text and someone will eventually
    # write a herbarium number in it.
    def render_inat_flag(row)
      return unless row.inat_row? && !row.matches?

      checkbox_field("inat", checked: model.inat_code,
                             label: :field_slip_extract_inat.l)
    end

    def render_confidence(row)
      return if row.confidence == "high"

      div do
        small do
          plain(:field_slip_extract_confidence.l(level: row.confidence))
        end
      end
    end

    # A disagreement still ticks (see `FieldSlipReview::Row#default_use?`),
    # so it is marked here rather than signalled by an empty box.
    def render_current_cell(row)
      current = row.current.to_s
      if current.blank?
        small { plain(:field_slip_extract_empty.l) }
      elsif row.conflict?
        div(class: "field-slip-extract-conflict") do
          render_current_value(row, current)
          div { small { plain(:field_slip_extract_replacing.l) } }
        end
      else
        render_current_value(row, current)
      end
    end

    # The iNat row's stored value is a Textile link
    # (`FieldSlipNotesBuilder.inat_link`), not plain text -- every other
    # row's `current` is a plain string or number. Rendered as a link
    # opening a new tab, so the reviewer keeps the form.
    def render_current_value(row, current)
      return plain(current) unless row.inat_row?
      return trusted_html(current.t) unless
        FieldSlipNotesBuilder.inat_link?(current)

      code = FieldSlipNotesBuilder.inat_code(current)
      Link(type: :external, content: "iNat #{code}",
           path: "#{FieldSlipNotesBuilder::INAT_OBSERVATION_URL}#{code}")
    end

    # The code row's tick is an attach, not a field write, so it says
    # so -- everything else gets a bare box under the "Save" header.
    def render_use_cell(row)
      if row.matches?
        small { plain(:field_slip_extract_matches.l) }
      elsif row.savable
        checkbox_field("use[#{row.field}]", checked: row.default_use?,
                                            label: use_label(row))
      elsif row.code_row?
        render_code_check_state
      else
        small { plain(:field_slip_extract_check_only.l) }
      end
    end

    # This only renders when the observation already has its slip, so
    # say what the check found rather than a generic "cross-check only".
    def render_code_check_state
      key = if @extract.code_mismatch
              :field_slip_extract_code_differs
            else
              :field_slip_extract_code_matches
            end
      small { plain(key.l) }
    end

    def use_label(row)
      row.code_row? ? :field_slip_extract_attach_code.l : false
    end

    # Locality, like the ID, is corrected through an autocompleter and
    # so needs a label -- but unlike the ID it is an ordinary
    # attribute write, so it keeps its tick box. The box is prefilled
    # with the suggested full name when the project already uses a
    # location the abbreviation obviously means; the flag above says
    # what the slip read.
    def render_location_section
      row = model.location_row
      return if row.blank? || !row.own_section?

      panel = Components::Panel.new(id: "field_slip_extract_location")
      render(panel) { |p| p.with_body { render_location_fields(row) } }
    end

    def render_location_fields(row)
      autocompleter_field("value[#{row.field}]",
                          type: :location, value: model.location_value,
                          label: :field_slip_extract_locality.l)
      render_current_note(row)
      checkbox_field("use[#{row.field}]",
                     checked: row.default_use?,
                     label: :field_slip_extract_apply.l)
    end

    def render_current_note(row)
      return if row.current.to_s.blank?

      div do
        small do
          plain(:field_slip_extract_currently_label.l)
          whitespace
          render_current_place(row.current)
        end
      end
    end

    def render_current_place(place)
      location = model.current_location
      return plain(place) unless location

      Link(type: :get, name: place, target: location_path(location.id),
           new_tab: true)
    end

    # The ID gets a separate section rather than a table cell. Two
    # reasons: a name autocompleter only renders its dropdown and
    # hidden id field when it has a label (`label: false` silently
    # drops the append slot they live in), and unlike every other
    # field this one creates a Naming and a Vote rather than writing
    # an attribute.
    def render_name_section
      row = model.name_row
      return if row.blank?

      # `with_body`, not a bare block: Panel is slot-based, and content
      # passed straight to it is discarded rather than rendered.
      Panel(id: "field_slip_extract_name") do |p|
        p.with_body do
          next render_proposed_name(row) if model.name_proposed

          render_name_field(row)
          render_name_feedback if @name_feedback.present?
          render_name_use(row)
          render_vote_field
        end
      end
    end

    # The resolver's create/disambiguate UI, rendered inside the form so
    # a radio choice (chosen_name) submits with the Save button.
    def render_name_feedback
      render(Components::Form::NameFeedback.new(
               button_name: :field_slip_extract_save.l,
               given_name: @approved_name.to_s,
               names: @name_feedback[:names],
               valid_names: @name_feedback[:valid_names],
               suggest_corrections:
                 @name_feedback[:suggest_corrections].present?,
               parent_deprecated: @name_feedback[:parent_deprecated].presence
             ))
    end

    def render_name_field(row)
      autocompleter_field("value[#{row.field}]",
                          type: :name, value: row.extracted,
                          label: :field_slip_extract_id.l,
                          help: :field_slip_extract_id_help.l,
                          help_collapse: true, help_placement: :above)
    end

    # Proposing it again would only add a second Naming or reset the
    # reviewer's vote, so the read is shown without a tick box.
    def render_proposed_name(row)
      div do
        strong { plain(append_colon(:field_slip_extract_id.l)) }
        plain(row.extracted.to_s)
      end
      render_name_proposed_note
    end

    def render_name_proposed_note
      div do
        small do
          plain(:field_slip_extract_name_already_proposed.l(
                  name: model.name_proposed
                ))
        end
      end
    end

    # Ticked by default only when the ID already resolves to a name MO
    # holds. An unrecognized one -- "Lumpy Bracket" -- starts clear, so
    # creating a Name is always something the reviewer chose to do.
    def render_name_use(row)
      checkbox_field("use[#{row.field}]",
                     checked: model.name_known,
                     label: :field_slip_extract_propose.l)
    end

    # "Promising" -- a slip's ID is the collector's determination, worth
    # more than a guess and less than the reviewer's own certainty.
    #
    # `to_f` is load-bearing: `Vote.confidence_menu`'s values are Floats
    # ("2.0"), so passing the Integer constant matched no option and the
    # browser fell back to the FIRST one -- "I'd Call It That", the
    # strongest vote and the opposite of the intended default.
    def render_vote_field
      select_field("vote", Vote.confidence_menu,
                   label: :field_slip_extract_vote.l,
                   value: Vote::NEXT_BEST_VOTE.to_f)
    end
  end
end
