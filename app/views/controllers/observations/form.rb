# frozen_string_literal: true

# Form for creating or editing observations. Includes image upload,
# location autocomplete, naming (on create), specimen fields, notes,
# projects, and species lists. Rendered by
# `ObservationsController#{new,edit}`.
#
# @example Usage
#   render(Views::Controllers::Observations::Form.new(
#     @observation,
#     mode: :create,
#     user: @user,
#     location: @location,
#     good_images: @good_images,
#     # ... other params
#   ))
module Views::Controllers::Observations
  # rubocop:disable-next Metrics/ClassLength
  class Form < ::Components::ApplicationForm
    include NotesPanel

    FORM_ATTR_DEFAULTS = {
      mode: nil,
      user: nil,
      location: nil,
      good_images: [],
      sibling_images: [],
      exif_data: {},
      given_name: nil,
      place_name: nil,
      default_place_name: nil,
      dubious_where_reasons: nil,
      vote: nil,
      names: [],
      valid_names: [],
      reasons: nil,
      suggest_corrections: false,
      parent_deprecated: nil,
      collectors_name: nil,
      collectors_number: nil,
      herbarium_name: nil,
      herbarium_id: nil,
      accession_number: nil,
      projects: [],
      submitted_project_ids: nil,
      lists: [],
      submitted_list_ids: nil,
      error_checked_projects: [],
      suspect_checked_projects: [],
      cross_prefix_projects: [],
      slip_target_project: nil,
      field_code: nil
    }.freeze

    def initialize(model, **attrs)
      FORM_ATTR_DEFAULTS.each do |attr, default|
        instance_variable_set(:"@#{attr}", attrs.fetch(attr, default))
      end
      remaining = attrs.except(*FORM_ATTR_DEFAULTS.keys)
      super(model, **remaining)
    end

    def around_template
      @attributes[:data] = form_data_attributes
      @attributes[:multipart] = true
      super
    end

    def view_template
      render_images_details_panel
      render_naming_specimen_panel
      render_notes_panel
      render_projects_panel if show_projects?
      render_lists_panel if show_lists?
      render_submit_row
    end

    private

    # --- Configuration ---

    def create?
      @mode == :create
    end

    def update?
      @mode == :update
    end

    def button_name
      create? ? :create.ti : :save_edits.ti
    end

    # Log Change controls whether this edit bumps the observation's
    # RSS/activity-log entry.
    def render_submit_row
      div(class: "text-center") do
        render_log_change if update?
        submit(button_name, disable_with: :submitting.ti)
      end
    end

    # String, not Symbol -- log_change isn't an Observation attribute,
    # and the controller reads it as a bare params[:log_change], not
    # params[:observation][:log_change].
    def render_log_change
      checkbox_field(
        "log_change",
        label: :form_observations_log_change,
        checked: true,
        wrap_class: "d-inline-block mr-3"
      )
    end

    # Override Superform's form_action to include approval query params
    # Only include these params when present (after validation warning)
    def form_action
      params = {
        controller: "observations",
        action: create? ? :create : :update,
        only_path: true
      }
      params[:id] = model.id if model.persisted?
      params[:approved_name] = @given_name if @given_name.present?
      params[:approved_where] = @place_name if @place_name.present?
      url_for(params)
    end

    def form_data_attributes
      {
        controller: "form-images--observation form-images--exif map",
        action:
          "map:reenableBtns@window->form-images--exif#reenableButtons",
        map_autocompleter__location_outlet:
          "#observation_location_autocompleter",
        map_open: "false",
        form_images__exif_autocompleter__location_outlet:
          "#observation_location_autocompleter",
        form_images__exif_map_outlet: "#observation_form",
        get_template_uri:
          images_item_template_path(target_type: "Observation"),
        record_param: "observation",
        upload_max_size: MO.image_upload_max_size.to_s,
        localization: image_upload_localization.to_json,
        form_images__observation_target: "form",
        exif_used: (!create?).to_s
      }
    end

    def image_upload_localization
      max = (MO.image_upload_max_size.to_f / 1024 / 1024).round
      {
        uploading_text: :form_observations_uploading_images.t,
        image_too_big_text: :form_observations_image_too_big.t(max: max),
        creating_observation_text: :form_observations_creating_observation.t,
        months: :all_months.t,
        show_on_map: :show_on_map.t,
        something_went_wrong: :form_observations_upload_error.t
      }
    end

    # --- Images + Details Panel ---

    def render_images_details_panel
      render(images_details_panel) do |panel|
        panel.with_heading { "#{:images.ti} + #{:show_observation_details.l}" }
        render_thumb_image_id_field
        render_images_body(panel)
        render_upload_body(panel)
        render_details_body(panel)
      end
    end

    # Emitted before the carousel's thumb-select radios (same `name`,
    # `Form::UploadGallery::Item#button_to_set_thumb_img`) so a
    # checked radio is posted after this hidden field and wins --
    # posted after this one, the checked radio's value wins in Rails'
    # param parsing. A hidden input has no visual footprint, so
    # moving it ahead of render_images_body/render_upload_body
    # doesn't affect layout.
    def render_thumb_image_id_field
      input(type: "hidden", name: "observation[thumb_image_id]",
            value: "", autocomplete: "off")
    end

    def images_details_panel
      Components::Panel.new(
        id: "observation_images_details",
        collapsible: true,
        collapse_target: ".observation_images_details_inner",
        expanded: true
      )
    end

    def render_upload_body(panel)
      panel.with_body(collapse: true, classes: "border-top",
                      id: "observation_upload") do
        render(Upload.new(form: self, good_images: @good_images,
                          observation: model))
      end
    end

    def render_images_body(panel)
      panel.with_body(collapse: true, classes: "p-0",
                      id: "observation_images") do
        render(Components::Form::UploadGallery.new(
                 images: @good_images,
                 sibling_images: @sibling_images,
                 exif_data: @exif_data,
                 obs_thumb_id: model.thumb_image_id,
                 user: @user
               ))
      end
    end

    def render_details_body(panel)
      panel.with_body(collapse: true, classes: "border-top",
                      id: "observation_details") do
        render(Details.new(
                 form: self,
                 observation: model,
                 mode: @mode,
                 button_name: button_name,
                 location: @location,
                 default_place_name: @default_place_name,
                 dubious_where_reasons: @dubious_where_reasons
               ))
      end
    end

    # --- Naming + Specimen Panel ---

    def render_naming_specimen_panel
      render(naming_specimen_panel) do |panel|
        panel.with_heading { "#{:identification.ti} + #{:specimen.ti}" }
        panel.with_body(collapse: true) do
          render_name_feedback if create? && @given_name.present?
          render_naming_specimen_row
        end
      end
    end

    def naming_specimen_panel
      Components::Panel.new(
        id: "observation_naming_specimen",
        collapsible: true,
        collapse_target: "#observation_naming_specimen_inner",
        expanded: create?
      )
    end

    def render_name_feedback
      render(Components::Form::NameFeedback.new(
               button_name: button_name,
               given_name: @given_name,
               names: @names,
               valid_names: @valid_names,
               suggest_corrections: @suggest_corrections,
               parent_deprecated: @parent_deprecated.presence
             ))
    end

    def render_naming_specimen_row
      Row do
        render_naming_column if create?
        render_specimen_column
      end
    end

    def render_naming_column
      Column(xs: 12, md: 6) do
        render(Views::Controllers::Observations::Namings::Fields.new(
                 form: self,
                 vote: @vote,
                 given_name: @given_name || "",
                 reasons: @reasons,
                 show_reasons: false,
                 context: "blank",
                 create: true,
                 name_help: :form_naming_name_help_leave_blank.t,
                 unfocused: true
               ))
      end
    end

    def render_specimen_column
      Column(xs: 12, md: 6) do
        render(Specimen.new(
                 form: self,
                 observation: model,
                 mode: @mode,
                 field_code: editable_field_code,
                 collectors_name: @collectors_name,
                 collectors_number: @collectors_number,
                 herbarium_name: @herbarium_name,
                 herbarium_id: @herbarium_id,
                 accession_number: @accession_number
               ))
      end
    end

    # Value for the field-code input: the incoming param (a QR scan, or a
    # failed submit being re-rendered) else the slip already on the record.
    def editable_field_code
      @field_code || (model.persisted? ? model.field_slip&.code : nil)
    end

    # --- Notes Panel: see Form::NotesPanel mixin ---

    # --- Projects Panel ---

    def show_projects?
      @projects.any? || @error_checked_projects.any? ||
        @suspect_checked_projects.any? || @cross_prefix_projects.any?
    end

    def render_projects_panel
      render(Projects.new(
               form: self,
               observation: model,
               user: @user,
               button_name: button_name,
               projects: @projects,
               submitted_project_ids: @submitted_project_ids,
               error_checked_projects: @error_checked_projects,
               suspect_checked_projects: @suspect_checked_projects,
               cross_prefix_projects: @cross_prefix_projects,
               slip_target_project: @slip_target_project
             ))
    end

    # --- Species Lists Panel ---

    def show_lists?
      @lists.any?
    end

    def render_lists_panel
      render(Lists.new(
               form: self,
               observation: model,
               lists: @lists,
               submitted_list_ids: @submitted_list_ids
             ))
    end
  end
end
