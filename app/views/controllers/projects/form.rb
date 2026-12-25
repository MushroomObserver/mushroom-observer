# frozen_string_literal: true

# Phlex form for creating/editing projects. Rendered by
# `ProjectsController#new` and the Admin/Details tab
# (`Projects::AdminController#show`).
module Views::Controllers::Projects
  class Form < ::Components::ApplicationForm
    prop :dates_any, _Boolean
    prop :upload_params, _Nilable(Hash), default: nil
    prop :dirty_form, _Boolean, default: false
    prop :dubious_where_reasons, _Nilable(_Array(_Tuple(Symbol, Hash))),
         default: nil
    # Project#place_name= only ever resolves-or-clears +location+ (no
    # free-text fallback), so a just-submitted, still-unresolved name
    # can't be read back off `model` -- the controller threads it
    # through explicitly instead. See ProjectsController::Creation#
    # cleanup_failed_project_creation.
    prop :raw_place_name, _Nilable(String), default: nil
    # Set on the Admin tab, where an admin can say whether to be
    # emailed this project's alerts. Absent on the new-project form,
    # which has no project to subscribe to yet.
    prop :user, _Nilable(::User), default: nil
    # Echoes back a deferred upload (see deferred_upload_fields) from
    # an earlier failed submission, so resubmitting the new-project
    # form doesn't silently lose or re-upload it.
    prop :new_image_id, _Nilable(String), default: nil

    # Adds the dirty-form Stimulus controller to the rendered <form>
    # tag when the caller opts in. Used on the Admin/Details tab to
    # warn the user before navigating away from unsaved changes.
    def around_template
      if @dirty_form
        @attributes[:data] ||= {}
        existing = @attributes[:data][:controller]
        @attributes[:data][:controller] =
          [existing, "dirty-form"].compact.join(" ").strip
        @attributes[:data][:action] =
          [@attributes[:data][:action],
           "submit->dirty-form#allowSubmit"].compact.join(" ").strip
      end
      super
    end

    def view_template
      super do
        render_open_membership
        render_title
        render_summary
        render_field_slip_prefix
        render_location
        render(Components::Form::LocationFeedback.new(
                 dubious_where_reasons: @dubious_where_reasons,
                 button: submit_text
               ))
        render_approved_where_hidden
        render_dates_section
        render_image_management if @upload_params
        render_alert_subscriptions
        render_add_automatically
        submit(submit_text, center: true)
      end
    end

    private

    # Each admin says whether to be one of the people alerted, for the
    # project rather than per source (#5721). The checkbox saves with
    # the rest of the form, so the page keeps one Save.
    def render_alert_subscriptions
      return unless offer_alerts?

      div(class: "mt-4") do
        checkbox_field("alert_subscription",
                       label: :project_alerts_subscribe.l,
                       checked: model.alerts?(@user))
      end
    end

    # Whether MO adds the Observations matching this project without
    # anyone starting it (#5853). MO's switch alone: each source
    # carries its own where that source is configured, and
    # iNaturalist's is in its panel on the External Sites tab.
    # Offered once the project exists, like the subscription above: it is
    # what the project matches that decides what arrives, and a new one
    # matches nothing yet.
    def render_add_automatically
      return unless model&.persisted?

      div(class: "mt-4") do
        checkbox_field(:add_automatically,
                       label: :project_review_add_automatically.l,
                       help: :project_review_add_automatically_help.t,
                       help_collapse: true)
      end
    end

    # A project with no target taxa in no particular place has nothing
    # to alert about, so it is not offered.
    def offer_alerts?
      return false if @user.nil? || model.nil? || !model.persisted?

      model.alertable?
    end

    def form_action
      return projects_path if model.nil? || !model.persisted?

      project_path(model)
    end

    def render_open_membership
      checkbox_field(:open_membership,
                     label: :form_projects_open_membership,
                     wrap_class: "form-group")
    end

    def render_title
      text_field(:title,
                 label: :form_projects_title,
                 data: { autofocus: true })
    end

    def render_summary
      textarea_field(:summary, rows: 5,
                               label: :summary.ti,
                               help: :shared_textile_help.l,
                               help_collapse: true,
                               help_well: false)
    end

    def render_field_slip_prefix
      text_field(:field_slip_prefix,
                 label: :field_slip_prefix.ti)
    end

    def render_location
      autocompleter_field(:place_name, type: :location,
                                       label: :where.ti,
                                       value: @raw_place_name ||
                                              model.place_name(current_user),
                                       hidden_name: :location_id,
                                       hidden_value: location_hidden_value)
    end

    # `@raw_place_name` is set only on a failed-validation resubmit,
    # when the typed text didn't resolve to a Location -- the hidden
    # id must stay blank in that case rather than pointing at the
    # model's previous (and now stale) location.
    def location_hidden_value
      return nil if @raw_place_name.present?

      model.location_id
    end

    def render_approved_where_hidden
      return if @raw_place_name.blank?

      hidden_field("approved_where", value: @raw_place_name)
    end

    def render_dates_section
      div(class: "form-group") do
        p { "*#{:form_projects_date_range.t}*".t }
        p { :form_projects_dates_explain.t }
        div(data: { controller: "collapse-switch" }) do
          render_dates_any_radios
          render_dates_fields
        end
      end
    end

    # `dates_any` is UI state passed in from the controller, not a Project
    # attribute, so we use the String form of `radio_field` (via
    # RadioCollapse) to emit `name="project[dates_any]"` without
    # trying to bind through Superform's `field(...)`. "Accept any
    # dates" is the default, so it's listed first.
    def render_dates_any_radios
      render(Components::Form::RadioCollapse.new(
               form: self, field: "project[dates_any]", option_value: "true",
               label: :form_projects_accept_any_dates.t,
               value: @dates_any
             ))
      render(Components::Form::RadioCollapse.new(
               form: self, field: "project[dates_any]", option_value: "false",
               label: :form_projects_enforce_date_range.t,
               value: @dates_any
             ))
    end

    # Collapsed unless "Enforce date range" (dates_any: false) is
    # selected -- collapse-switch disables+clears these fields while
    # hidden so a stale date doesn't submit alongside "Accept any
    # dates".
    def render_dates_fields
      Collapsible(expanded: !@dates_any,
                  data: { collapse_switch_target: "panel",
                          collapse_switch_type: "false" }) do
        div(class: "form-inline ml-4") do
          date_field(:start_date,
                     label: :form_projects_start_date,
                     wrap_class: "mr-4")
          date_field(:end_date,
                     label: :form_projects_end_date)
        end
      end
    end

    # A new project has no id yet for the reuse-an-existing-image
    # link or the turbo-upload flow to point at, so its selected file
    # submits as a plain part of this create form instead (see
    # new_record_upload_fields).
    def render_image_management
      div(class: "mb-3", data: { controller: "image-attachment" }) do
        if model.persisted?
          render_persisted_image_management
        else
          render_new_project_upload_fields
        end
      end
    end

    def render_persisted_image_management
      render(CurrentImage.new(target: model))
      div(class: "mb-2") do
        render_reuse_image_button
        whitespace
        render_project_turbo_upload_fields
      end
    end

    def render_reuse_image_button
      tab = ::Tab::Project::ReuseImage.new(project: model)
      Button(type: :get, name: tab.title, target: tab.path,
             icon: tab.html_options[:icon], show_label: :always)
    end

    def render_project_turbo_upload_fields
      turbo_upload_fields(
        target_type: "Project", target_id: model.id,
        file_field_label: :form_projects_image_upload.l,
        copyright_holder: @upload_params[:copyright_holder],
        copyright_year: @upload_params[:copyright_year],
        licenses: @upload_params[:licenses],
        upload_license_id: @upload_params[:upload_license_id],
        preview_class: "banner-image-wrap mb-2"
      )
    end

    def render_new_project_upload_fields
      new_record_upload_fields(
        field_namespace: "project[image]",
        file_field_label: :form_projects_image_upload.l,
        image_id_field_name: "project[new_image_id]",
        image_id_value: @new_image_id,
        copyright_holder: @upload_params[:copyright_holder],
        copyright_year: @upload_params[:copyright_year],
        licenses: @upload_params[:licenses],
        upload_license_id: @upload_params[:upload_license_id],
        preview_class: "banner-image-wrap mb-2"
      )
    end

    def submit_text
      model.persisted? ? :save_edits.ti : :create.ti
    end
  end
end
