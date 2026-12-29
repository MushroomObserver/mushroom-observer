# frozen_string_literal: true

# Phlex form for creating/editing projects. Rendered by
# `ProjectsController#new` and the Admin/Details tab
# (`Projects::AdminController#show`).
module Views::Controllers::Projects
  class Form < ::Components::ApplicationForm
    prop :dates_any, _Boolean
    prop :dirty_form, _Boolean, default: false
    prop :dubious_where_reasons, _Nilable(_Array(_Tuple(Symbol, Hash))),
         default: nil
    # Project#place_name= only ever resolves-or-clears +location+ (no
    # free-text fallback), so a just-submitted, still-unresolved name
    # can't be read back off `model` -- the controller threads it
    # through explicitly instead. See ProjectsController::Creation#
    # cleanup_failed_project_creation.
    prop :raw_place_name, _Nilable(String), default: nil
    prop :user, ::User
    # Set when this load came from a reuse pick (Images::ReuseController
    # #update redirects here with image_id=) and the project already
    # has an attached image to fall back to -- the form offers a
    # Reset link back to this page with no image_id, so the picked
    # image doesn't become the only way to see the current one again.
    # A new project, or one with no image yet, has nothing to reset
    # to, so this is always false for both.
    prop :show_reset_link, _Boolean, default: false

    # Adds the dirty-form Stimulus controller to the rendered <form>
    # tag when the caller opts in (warns before navigating away from
    # unsaved changes, on the Admin/Details tab). Also puts
    # image-attachment on the <form> tag itself, not just the image
    # section, when there's an image to upload -- so drag/drop/paste
    # work on the whole form, the same scope as Observation's and
    # GlossaryTerm's upload controllers.
    def around_template
      @attributes[:data] ||= {}
      add_form_controller("image-attachment")
      if @dirty_form
        add_form_controller("dirty-form")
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
        render_image_management
        render_alert_subscriptions
        render_add_automatically
        submit(submit_text, center: true)
      end
    end

    private

    def add_form_controller(identifier)
      @attributes[:data][:controller] =
        [@attributes[:data][:controller], identifier].compact.join(" ").strip
    end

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
      return false if model.nil? || !model.persisted?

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
      div(class: "form-group pb-2 border-bottom") do
        p { strong { :form_projects_date_range.l } }
        p { :form_projects_dates_explain.l }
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

    # One image slot for both new and persisted projects -- the file
    # (or a reuse pick) stages in the same slot either way and
    # attaches when this form submits. Reuse works for a new project
    # too: Tab::Project::ReuseImage omits target_id when the project
    # has no id yet, which Images::Attachable#find_target! and
    # ReuseController#update's redirect both treat as "picking for a
    # project not created yet."
    def render_image_management
      div(class: "form-group pb-3 border-bottom") do
        p { strong { :banner.ti } }
        render_image_attachment
        hidden_field("project[image_id]", value: model.image_id,
                                          data: { image_attachment_target:
                                                  "imageId" })
      end
    end

    def render_image_attachment
      render(Components::Form::ImageAttachment.new(
               image: model.image, user: @user, record_param: :project,
               file_field_label: :image_attachment_upload.l,
               preview_class: "banner-image-wrap banner-image-wrap-form mb-2",
               crop_hint: :form_projects_image_crop_hint.l
             )) do |ui|
        ui.with_reuse_button { render_reuse_image_button }
        ui.with_reset_button { render_reset_staged_image_link } if
          @show_reset_link
      end
    end

    def render_reuse_image_button
      tab = ::Tab::Project::ReuseImage.new(project: model)
      Button(type: :get, name: tab.title, target: tab.path,
             icon: tab.html_options[:icon], show_label: :always)
    end

    # Undoes a reuse pick that hasn't been saved -- drops back to this
    # page with no image_id, so the slot shows the project's current
    # image (or, for a new project, a blank slot) again instead of the
    # picked one staying stuck until Save.
    def render_reset_staged_image_link
      path = if model.persisted?
               project_admin_path(project_id: model.id)
             else
               new_project_path
             end
      Button(type: :get, name: :image_reset_pick.l, target: path,
             size: :sm, show_label: :always)
    end

    def submit_text
      model.persisted? ? :save_edits.ti : :create.ti
    end
  end
end
