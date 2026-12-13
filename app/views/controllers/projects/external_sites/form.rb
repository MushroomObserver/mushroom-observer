# frozen_string_literal: true

# Where a project's observations may come from on iNaturalist, and what
# MO may do about them (#5416). Rendered by
# `Projects::ExternalSitesController#index`, inside that site's panel.
#
# The settings carry what they would bring in -- the observations
# matching them that MO does not already hold -- so an admin sees what
# a setting means before turning importing on, and the count is what
# decides whether it may be turned on.
module Views::Controllers::Projects::ExternalSites
  class Form < ::Components::ApplicationForm
    prop :project, ::Project
    prop :candidates, ::Inat::CandidateCount::Candidates

    def initialize(model, **attrs)
      super
    end

    def view_template
      super do
        render_remote_project_field
        render_candidates_line
        render_import_state
      end
    end

    private

    def render_candidates_line
      render(Views::Controllers::Projects::Candidates.new(
               candidates: @candidates
             ))
    end

    # Two states in one place: what the saved project resolved to, and
    # the field for naming one. The clear button swaps them back without
    # a round trip; the change saves with the rest of the form.
    def render_remote_project_field
      div(class: "mt-3", data: { controller: "remote-project" }) do
        render_remote_project_display
        render_remote_project_entry
      end
    end

    def render_remote_project_display
      div(data: { remote_project_target: "display" }, hidden: !resolved?) do
        label(for: field(:remote_project_id).dom.id) do
          plain(append_colon(:project_sites_remote_project.l))
        end
        whitespace
        render_remote_project_link
        render_clear_button
      end
    end

    def render_remote_project_link
      Link(type: :external, content: model.remote_project_name.to_s,
           path: model.remote_url.to_s)
    end

    # An anchor, not a bare <button>: the browser paints a plain button
    # its own box, and the site's other stripped buttons only escape
    # that through the form.button_to reset in _links_buttons_alerts.
    def render_clear_button
      Button(tag: :a, variant: :strip, icon: :delete, href: "#",
             role: "button", class: "text-danger ml-2",
             title: :project_sites_clear_remote_project.l,
             data: { action: "remote-project#clear:prevent" })
    end

    def render_remote_project_entry
      div(data: { remote_project_target: "entry" }, hidden: resolved?) do
        text_field(:remote_project_id,
                   label: :project_sites_remote_project.l, inline: true,
                   help: :project_sites_remote_project_help.t,
                   help_collapse: true,
                   button: :save.ti, button_type: :submit,
                   data: { remote_project_target: "input" })
      end
    end

    # Nobody chooses this: a count that is known and fits turns
    # importing on, so the page says where the count leaves it
    # rather than offering a box (#5853).
    def render_import_state
      p(class: "mt-3") { import_state_text }
    end

    def import_state_text
      return :project_sites_imports_enabled.t if model.importing?

      :project_sites_imports_disabled.t(
        cap: ::Inat::Constants::IMPORT_CAP
      )
    end

    def resolved?
      model.remote_project_name.present?
    end

    def form_action
      if model.persisted?
        project_external_site_path(project_id: @project.id, id: model.id)
      else
        project_external_sites_path(project_id: @project.id)
      end
    end
  end
end
