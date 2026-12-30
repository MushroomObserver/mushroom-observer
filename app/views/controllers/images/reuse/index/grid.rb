# frozen_string_literal: true

# The paginated grid of thumbnails shared by the full-page `Index`
# (Project/Profile, and a direct visit for any target) and `Modal`
# (the turbo_stream body of Observation/GlossaryTerm's Reuse modal,
# opened from their forms). `Observation`/`GlossaryTerm` get a
# checkbox per card plus one "Add selected" button -- multiple picks
# stage into the caller's carousel via JS, nothing attaches here.
# `User`/`Project` keep the original click-to-attach behavior, since
# they hold only one image and have no carousel to stage into.
module Views::Controllers::Images::Reuse
  class Index::Grid < Views::Base
    MULTI_SELECT_TARGETS = [::Observation, ::GlossaryTerm].freeze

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

    def view_template
      unless multi_select?
        render(Index::Form.new(target: @target,
                               panel_mode: @render_pagination))
      end
      render_inline_pagination(:top)
      render_image_grid
      render_inline_pagination(:bottom)
      render_add_selected_button if multi_select?
    end

    private

    def multi_select?
      MULTI_SELECT_TARGETS.any? { |klass| @target.is_a?(klass) }
    end

    # `@render_pagination` doubles as "this grid is rendered inside
    # the Reuse panel, not the full page" -- the two are the same
    # condition everywhere this grid is used (see Images::ReuseController).
    def panel_mode?
      @render_pagination
    end

    def render_inline_pagination(position)
      return unless @render_pagination
      return if position == :bottom && @pagination_data.num_pages <= 1

      render(::Views::Layouts::Header::IndexPaginationNav.new(
               pagination_data: @pagination_data, position: position,
               request_url: @request_url, link_data: pagination_link_data
             )) do |nav|
        nav.with_sorter { render_all_users_sorter }
      end
    end

    def pagination_link_data
      return {} unless panel_mode?

      { action: "click->form-images--reuse-panel#refresh:prevent" }
    end

    # "Show: [My images]"/"[All images]" -- same choice Index offers
    # through its layout sorter slot, refreshed in place here via the
    # panel's Stimulus action instead of autosubmitting a GET form.
    def render_all_users_sorter
      render(Components::Navbar::Text.new(class: "mx-0 pr-2")) do
        append_colon(:show.ti)
      end
      render_all_users_select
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
                 action: "change->form-images--reuse-panel#refresh:prevent",
                 "form-images--reuse-panel-base-url-param":
                   Index::Form.reuse_path_for(@target)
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
      render(::Components::Grid::Box.new(id: image.id)) do
        Panel(class: "h-100") do |panel|
          panel.with_thumbnail { render_card_thumbnail(image) }
          panel.with_body { render_image_card_body(image) }
        end
      end
    end

    def render_card_thumbnail(image)
      InteractiveImage(
        user: @user, image: image, votes: false, full_width: true,
        show_filename_row: false, extra_classes: "image-to-reuse",
        lazyload: true,
        **thumbnail_link_args(image)
      )
    end

    def thumbnail_link_args(image)
      return {} if multi_select?
      return panel_stage_thumbnail_args(image) if panel_mode?

      { image_link: Index::Form.attach_path_for(image.id, @target),
        link_method: :post }
    end

    # Panel context: clicking the thumbnail stages the pick (GET
    # fetch + turbo_stream replace) instead of posting and leaving
    # the page. `link_method: :get` keeps the stretched link a plain
    # `<a>`, not a nested `button_to` form; the click is intercepted
    # on the outer wrapper, where the bubbled event still reaches it.
    def panel_stage_thumbnail_args(image)
      stage_path = Index::Form.stage_path_for(image.id, @target)
      {
        image_link: stage_path, link_method: :get,
        data: {
          action: "click->form-images--reuse-panel#stage:prevent",
          "form-images--reuse-panel-url-param": stage_path
        }
      }
    end

    def render_image_card_body(image)
      div(class: "d-flex flex-column justify-content-between h-100") do
        div(class: "mb-2") do
          render_filename_and_badge_row(image)
          render_image_card_when_who(image)
        end
        multi_select? ? render_select_checkbox(image) : render_use_button(image)
      end
    end

    def render_filename_and_badge_row(image)
      div(class: "d-flex justify-content-between align-items-center") do
        render(::Components::Image::OriginalFilenameRow.new(image: image))
        Badge(type: :id, object: image, size: :lg)
      end
    end

    def render_image_card_when_who(image)
      span(class: "nowrap-ellipsis") do
        span { image.when.web_date }
        if @all_users
          plain(": ")
          Link(type: :user, user: image.user)
        end
      end
    end

    def render_use_button(image)
      return render_panel_stage_button(image) if panel_mode?

      Button(type: :post, name: :use.ti,
             target: Index::Form.attach_path_for(image.id, @target))
    end

    def render_panel_stage_button(image)
      stage_path = Index::Form.stage_path_for(image.id, @target)
      Button(name: :use.ti,
             data: {
               action: "click->form-images--reuse-panel#stage:prevent",
               "form-images--reuse-panel-url-param": stage_path
             })
    end

    def render_select_checkbox(image)
      proxy = ::Components::ApplicationForm::FieldProxy.new(nil, "image_ids")
      render(::Components::ApplicationForm::CheckboxField.new(
               proxy, wrapper_options: { label: :image_reuse_select.l }
             )) do |cb|
        cb.option(image.id,
                  data: { "form-images--reuse-selections-target": "checkbox" })
      end
    end

    def render_add_selected_button
      div(class: "mt-2") do
        Button(
          name: :image_reuse_add_selected.l,
          variant: :primary,
          data: { action: "form-images--reuse-selections#addSelections" }
        )
      end
    end
  end
end
