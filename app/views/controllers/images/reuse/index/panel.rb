# frozen_string_literal: true

# Turbo_stream body of the Reuse picker, inserted inline before
# `#translators_credit` (see
# form-images--reuse-panel_controller.js) instead of a modal, so it
# scrolls in the page's normal flow. Wraps the same picker grid
# `Index` renders full-page (`Index::Grid`), minus page chrome, plus
# a Back-to-form control. `id: "reuse_panel"` is the fixed target a
# refresh/close removes or replaces.
module Views::Controllers::Images::Reuse
  class Index::Panel < Views::Base
    prop :target, _Union(::Observation, ::GlossaryTerm, ::User, ::Project)
    prop :user, _Nilable(::User), default: nil
    prop :objects, _Array(::Image)
    prop :pagination_data, ::PaginationData
    prop :all_users, _Boolean, default: false
    prop :request_url, ::String

    def view_template
      div(id: "reuse_panel", data: selections_data) do
        render_back_button
        strong { plain(:image_reuse_modal_title.l) }
        render(Index::Grid.new(
                 target: @target, user: @user, objects: @objects,
                 pagination_data: @pagination_data, all_users: @all_users,
                 render_pagination: true, request_url: @request_url
               ))
      end
    end

    private

    # Observation/GlossaryTerm's grid renders checkboxes and an "Add
    # selected" button -- wire the controller that collects them onto
    # an ancestor here, matching Grid's multi-select branch. A
    # single-image target's grid stays click-to-attach, no wiring
    # needed.
    def selections_data
      return {} unless Index::Grid::MULTI_SELECT_TARGETS.any? do |klass|
        @target.is_a?(klass)
      end

      {
        controller: "form-images--reuse-selections",
        "form-images--reuse-selections-template-uri-value":
          images_item_template_path(target_type: @target.class.name)
      }
    end

    def render_back_button
      div(class: "mb-2") do
        Button(name: :cancel.l, variant: :strip,
               data: { action: "form-images--reuse-panel#close" })
      end
    end
  end
end
