# frozen_string_literal: true

# Form for creating or editing project aliases. Rendered by
# `Projects::AliasesController#{new,edit}`. Project aliases map
# short names to Users, Participants or Locations for field slip forms.
#
# Uses a collapse-switch controller to show/hide the appropriate
# autocompleter based on the target_type select value.
module Views::Controllers::Projects::Aliases
  class Form < ::Components::ApplicationForm
    prop :user, ::User

    def around_template
      @attributes[:data] ||= {}
      @attributes[:data][:controller] = "collapse-switch"
      super
    end

    def view_template
      render(Components::Form::Errors.new(model: model))
      render_name_and_type_row
      render_user_autocompleter
      render_participant_autocompleter
      render_location_autocompleter
      submit(submit_text, class: "mb-5")
    end

    private

    def render_name_and_type_row
      Row do
        Column(xs: 12, sm: 6) { render_name_field }
        Column(xs: 12, sm: 6) { render_target_type_select }
      end
    end

    def render_name_field
      text_field(:name, label: :name.ti, inline: true)
    end

    def render_target_type_select
      select_field(
        :target_type,
        target_type_options,
        label: :project_alias_type,
        inline: true,
        data: {
          collapse_switch_target: "select",
          action: "collapse-switch#switch"
        }
      )
    end

    def target_type_options
      [
        [:location.ti, "location"],
        [:user.ti, "user"],
        [:participant.ti, "participant"]
      ]
    end

    def render_user_autocompleter
      Collapsible(expanded: panel_expanded?("user"),
                  data: { collapse_switch_target: "panel",
                          collapse_switch_type: "user" }) do
        autocompleter_field(
          :term,
          type: :user,
          label: :user.ti,
          value: user_term_value,
          hidden_name: :user_id,
          hidden_value: user_hidden_value
        )
      end
    end

    def render_participant_autocompleter
      Collapsible(expanded: panel_expanded?("participant"),
                  data: { collapse_switch_target: "panel",
                          collapse_switch_type: "participant" }) do
        autocompleter_field(
          :term,
          type: :participant,
          label: :participant.ti,
          value: term_value("Participant"),
          hidden_name: :participant_id,
          hidden_value: hidden_value("Participant")
        )
      end
    end

    def render_location_autocompleter
      Collapsible(expanded: panel_expanded?("location"),
                  data: { collapse_switch_target: "panel",
                          collapse_switch_type: "location" }) do
        autocompleter_field(
          :term,
          type: :location,
          label: :location.ti,
          value: location_term_value,
          hidden_name: :location_id,
          hidden_value: location_hidden_value
        )
      end
    end

    def panel_expanded?(type)
      current_type == type
    end

    def current_type
      (model.target_type || "location").downcase
    end

    def user_term_value = term_value("User")
    def location_term_value = term_value("Location")
    def user_hidden_value = hidden_value("User")
    def location_hidden_value = hidden_value("Location")

    def term_value(type)
      return "" unless model.target_type == type

      model.target&.format_name || ""
    end

    def hidden_value(type)
      model.target_type == type ? model.target_id : nil
    end

    def submit_text
      if model.new_record?
        :create_object.t(type: :project_alias)
      else
        :save.ti
      end
    end

    def form_action
      if model.new_record?
        url_for(controller: "projects/aliases", action: :create,
                project_id: model.project_id, only_path: true)
      else
        url_for(controller: "projects/aliases", action: :update,
                project_id: model.project_id, id: model.id,
                only_path: true)
      end
    end
  end
end
