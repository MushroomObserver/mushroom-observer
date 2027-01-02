# frozen_string_literal: true

# The paginated grid of thumbnails shared by the full-page `Index`
# (Project/Profile, and a direct visit for any target) and `Pane`
# (the turbo_stream body of any form's inline Reuse picker, opened via
# content-pane_controller.js). Inside the pane, `Observation`/
# `GlossaryTerm` get a checkbox per card that toggles immediately --
# checking stages that image into the caller's carousel via JS,
# unchecking removes it, nothing attaches here. `User`/`Project`, and
# any target reached by a direct full-page visit, pick one image at a
# time via its "Use" button, which attaches right away. Each card is
# an `Index::Item`.
module Views::Controllers::Images::Reuse
  class Index::Grid < Views::Base
    MULTI_SELECT_TARGETS = [::Observation, ::GlossaryTerm].freeze
    # All-images search is too slow to offer (see Images::ReuseController
    # #pattern_param_present?'s comment) -- these targets stay scoped to
    # the current user's images, with no toggle shown.
    HIDDEN_ALL_USERS_TOGGLE_TARGETS = [::User, ::Observation].freeze

    prop :target, _Union(::Observation, ::GlossaryTerm, ::User, ::Project)
    prop :user, _Nilable(::User), default: nil
    prop :objects, _Array(::Image)
    prop :pagination_data, ::PaginationData
    prop :all_users, _Boolean, default: false
    # The full-page `Index` already renders pagination via
    # `add_pagination` (FullPageBase's content_for-based layout
    # slots); only the modal's turbo_stream body (no layout) needs
    # this inline render instead.
    prop :render_pagination, _Boolean, default: false
    # Inline pagination links need the full request URL. Only
    # meaningful when `render_pagination` is true.
    prop :request_url, _Nilable(::String), default: nil
    # Ids already staged into the caller's carousel (or already
    # attached, for an edit form's existing images) -- pre-checks the
    # matching checkbox. See Images::ReuseController#checked_image_ids.
    prop :checked_image_ids, _Array(::Integer), default: -> { [] }
    # The current text in the search field, if any -- echoed back into
    # Index::PatternFilter so a refresh/repaginate doesn't clear it.
    prop :pattern, _Nilable(::String), default: nil

    def self.show_all_users_toggle?(target)
      HIDDEN_ALL_USERS_TOGGLE_TARGETS.none? { |klass| target.is_a?(klass) }
    end

    def view_template
      render_id_or_pattern_field
      render_inline_pagination(:top)
      render_image_grid
      render_inline_pagination(:bottom)
    end

    private

    def multi_select?
      MULTI_SELECT_TARGETS.any? { |klass| @target.is_a?(klass) }
    end

    # All-images search is too slow (see HIDDEN_ALL_USERS_TOGGLE_TARGETS),
    # so it offers the plain id lookup instead.
    def render_id_or_pattern_field
      if @all_users
        render(Index::IDForm.new(target: @target, pane_mode: pane_mode?))
      else
        render(Index::PatternFilter.new(target: @target,
                                        pane_mode: pane_mode?,
                                        pattern: @pattern))
      end
    end

    # `@render_pagination` doubles as "this grid is rendered inside
    # the Reuse pane, not the full page" -- the two are the same
    # condition everywhere this grid is used (see Images::ReuseController).
    def pane_mode?
      @render_pagination
    end

    def render_inline_pagination(position)
      return unless @render_pagination
      return if position == :bottom && @pagination_data.num_pages <= 1

      render(::Views::Layouts::Header::IndexPaginationNav.new(
               pagination_data: @pagination_data, position: position,
               request_url: @request_url, link_data: pagination_link_data
             )) do |nav|
        next unless self.class.show_all_users_toggle?(@target)

        nav.with_sorter { render_all_users_sorter }
      end
    end

    def pagination_link_data
      return {} unless pane_mode?

      { action: "click->content-pane#refresh:prevent" }
    end

    # "Show: [My images]"/"[All images]" -- same choice Index offers
    # through its layout sorter slot, refreshed in place here via the
    # pane's Stimulus action instead of autosubmitting a GET form.
    # `flex-bar` vertically centers the label against the select,
    # matching Index#render_all_users_toggle's full-page counterpart.
    def render_all_users_sorter
      div(class: "flex-bar") do
        render(Components::Navbar::Text.new(class: "mx-0 pr-2")) do
          append_colon(:show.ti)
        end
        render_all_users_select
      end
    end

    def render_all_users_select
      proxy = ::Components::ApplicationForm::FieldProxy.new(
        nil, "all_users", @all_users ? "1" : "0"
      )
      render(::Components::ApplicationForm::SelectField.new(
               proxy,
               collection: [[:image_reuse_just_yours.t, "0"],
                            [:image_reuse_all_users.t, "1"]],
               wrapper_options: { label: false, wrap_class: "mb-0" },
               data: {
                 action: "change->content-pane#refresh:prevent",
                 "content-pane-base-url-param":
                   Index::IDForm.reuse_path_for(@target)
               }
             ))
    end

    def render_image_grid
      PaginatedResults do
        Grid() do
          @objects.each { |image| render_image_card(image) }
        end
      end
    end

    def render_image_card(image)
      render(Index::Item.new(
               image: image, target: @target, user: @user,
               all_users: @all_users, multi_select: multi_select?,
               pane_mode: pane_mode?,
               checked: @checked_image_ids.include?(image.id)
             ))
    end
  end
end
