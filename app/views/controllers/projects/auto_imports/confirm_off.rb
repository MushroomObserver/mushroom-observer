# frozen_string_literal: true

module Views::Controllers::Projects::AutoImports
  # Confirms turning automatic iNaturalist importing off. Nothing is
  # asked of iNaturalist, so this renders complete; what it has to say
  # is whether an import is running and what should become of it
  # (#5853).
  class ConfirmOff < Views::Base
    # The suffix a modal trigger passes as `modal_id:`; the
    # element itself carries the modal_ prefix.
    MODAL_ID = "project_auto_import_off"

    prop :project_site, ::ProjectExternalSite
    prop :running_import, _Nilable(::InatImport), default: nil

    def view_template
      Modal(
        id: "modal_#{MODAL_ID}", title: :project_auto_import_off_title.l,
        user: current_user
      ) do |m|
        m.with_body { render_body }
        m.with_footer { render_buttons }
      end
    end

    private

    def render_body
      p { :project_auto_import_off_explanation.t }
      return unless @running_import

      p do
        :project_auto_import_running.t(
          count: @running_import.imported_count.to_i
        )
      end
    end

    # With an import running there are two ways out of it, and the
    # one that stops it says so plainly: the Observation being
    # imported finishes either way.
    def render_buttons
      render(Components::Modal::CloseButton.new)
      if @running_import
        render_turn_off(:project_auto_import_off_and_stop.l, stop: "1")
        render_turn_off(:project_auto_import_off_and_finish.l)
      else
        render_turn_off(:project_auto_import_off_confirm.l)
      end
    end

    # `confirm: false` and `icon: nil`: this modal is the confirmation,
    # and a second one opens behind it.
    def render_turn_off(name, **params)
      Button(type: :delete, name: name, variant: :primary,
             icon: nil, confirm: false, class: "ml-2",
             target: project_auto_import_path(
               project_id: @project_site.project_id, **params
             ))
    end
  end
end
