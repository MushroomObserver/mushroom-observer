# frozen_string_literal: true

# Turbo_stream body of the Reuse picker: the picker grid itself
# (`Index::Grid`), minus page chrome, inserted inline before `#footer`
# (see content-pane_controller.js) instead of a modal, so it scrolls
# in the page's normal flow. `id: "reuse_panel"` is the fixed target a
# refresh/close removes or replaces. The title/back-button chrome
# renders separately, in place of `#header` -- see `Index::Pane::Header`.
module Views::Controllers::Images::Reuse
  class Index::Pane < Views::Base
    prop :target, _Union(::Observation, ::GlossaryTerm, ::User, ::Project)
    prop :user, _Nilable(::User), default: nil
    prop :objects, _Array(::Image)
    prop :pagination_data, ::PaginationData
    prop :all_users, _Boolean, default: false
    prop :request_url, ::String
    # See Index::Grid's prop of the same name.
    prop :checked_image_ids, _Array(::Integer), default: -> { [] }
    # See Index::Grid's prop of the same name.
    prop :pattern, _Nilable(::String), default: nil

    def view_template
      div(id: "reuse_panel", data: selections_data) do
        render(Index::Grid.new(
                 target: @target, user: @user, objects: @objects,
                 pagination_data: @pagination_data, all_users: @all_users,
                 render_pagination: true, request_url: @request_url,
                 checked_image_ids: @checked_image_ids, pattern: @pattern
               ))
      end
    end

    private

    # Observation/GlossaryTerm's grid renders a toggling checkbox per
    # card -- wire the controller that fetches/removes each pick onto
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

    def multi_select?
      Index::Grid::MULTI_SELECT_TARGETS.any? { |klass| @target.is_a?(klass) }
    end
  end
end
