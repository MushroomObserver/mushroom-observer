# frozen_string_literal: true

# Turbo_stream body of the Reuse picker, inserted inline before
# `#footer` (see content-pane_controller.js) instead of a modal, so it
# scrolls in the page's normal flow. Wraps the same picker grid
# `Index` renders full-page (`Index::Grid`), minus page chrome, plus
# a title row with a cancel control. `id: "reuse_panel"` is the fixed
# target a refresh/close removes or replaces.
module Views::Controllers::Images::Reuse
  class Index::Pane < Views::Base
    prop :target, _Union(::Observation, ::GlossaryTerm, ::User, ::Project)
    prop :user, _Nilable(::User), default: nil
    prop :objects, _Array(::Image)
    prop :pagination_data, ::PaginationData
    prop :all_users, _Boolean, default: false
    prop :request_url, ::String

    def view_template
      div(id: "reuse_panel", data: selections_data) do
        render_title_row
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
    # single-image target picks via its "Use" button instead, no
    # wiring needed.
    def selections_data
      return {} unless multi_select?

      {
        controller: "form-images--reuse-selections",
        "form-images--reuse-selections-template-uri-value":
          images_item_template_path(target_type: @target.class.name)
      }
    end

    # Cancel sits right next to the title, not at the far right edge
    # of the full-width pane, where it would be easy to miss. `px-card`
    # aligns this row with the grid cards below it.
    def render_title_row
      div(class: "d-flex align-items-center mb-2 px-card") do
        strong(class: "mr-3") { plain(title) }
        Button(name: :back.ti, icon: :cancel, show_label: :always,
               variant: :outline, data: { action: "content-pane#close" })
      end
    end

    def title
      return :image_reuse_modal_title_multi.l if multi_select?

      :image_reuse_modal_title.l
    end

    def multi_select?
      Index::Grid::MULTI_SELECT_TARGETS.any? { |klass| @target.is_a?(klass) }
    end
  end
end
