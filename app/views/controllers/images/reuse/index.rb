# frozen_string_literal: true

# Full-page action template for the shared
# `Images::ReuseController#index` — "pick an existing image to attach
# to this Observation / GlossaryTerm / your profile" page.
# `params[:target_type]`/`params[:target_id]` (see config/routes.rb)
# pick the target; this view dispatches the few bits that differ per
# target (title wording, context-nav tabs) and renders the
# per-target-appropriate picker grid via `Index::Grid`.
#
# Every form reaches the same grid through a turbo_stream-rendered
# `Index::Pane` instead, loaded inline via content-pane_controller.js.
# This full-page view stays reachable as a direct visit to the picker,
# outside any form context.
module Views::Controllers::Images::Reuse
  class Index < Views::FullPageBase
    prop :target, _Union(::Observation, ::GlossaryTerm, ::User, ::Project)
    prop :user, _Nilable(::User), default: nil
    prop :objects, _Array(::Image)
    prop :pagination_data, ::PaginationData
    prop :all_users, _Boolean, default: false
    prop :pattern, _Nilable(::String), default: nil

    def view_template
      add_page_title(:image_reuse_title.t(name: target_display_name))
      add_target_context_nav
      container_class(:full)
      add_all_users_toggle_to_sorter_slot
      add_pagination(@pagination_data)

      render(Index::Grid.new(
               target: @target, user: @user, objects: @objects,
               pagination_data: @pagination_data, all_users: @all_users,
               pattern: @pattern
             ))
    end

    private

    def target_display_name
      case @target
      when ::Observation then viewer_aware_unique_format_name(@target, @user)
      when ::GlossaryTerm then @target.unique_format_name
      when ::User then @target.legal_name
      when ::Project then @target.title.presence || :project.l
      end
    end

    def add_target_context_nav
      return if @target.new_record?

      case @target
      when ::Observation
        add_context_nav(
          ::Tab::Observation::ImagesReuse.new(observation: @target)
        )
      when ::GlossaryTerm
        add_context_nav(::Tab::GlossaryTerm::ImageForm.new(term: @target))
      end
    end

    ############################################################################
    # "Show: [My images]" / "[All images]" auto-submitting select,
    # shaped like `Header::Sorter` (a flex-bar label + control).
    # Rendered into the pagination row's sorter slot before
    # `add_pagination` -- `add_pagination` renders the pagination nav
    # immediately and reads `content_for(:sorter)` at that point, so
    # the select has to be set up here, not from `Form` (which renders
    # later, nested inside the body).

    def add_all_users_toggle_to_sorter_slot
      return unless Index::Grid.show_all_users_toggle?(@target)

      content_for(:sorter) { capture { render_all_users_toggle } }
    end

    def render_all_users_toggle
      # rubocop:disable-next MO/NoHandRolledFormTag
      form(action: Index::IDForm.reuse_path_for(@target), method: :get,
           class: "flex-bar sorter",
           data: { turbo: "false", controller: "autosubmit",
                   autosubmit_delay_value: "0" }) do
        render(Components::Navbar::Text.new(
                 class: class_names("mx-0 pr-2",
                                    Components::Column.mobile_hide_classes)
               )) { append_colon(:show.ti) }
        render_all_users_select
      end
    end

    def render_all_users_select
      proxy = Components::ApplicationForm::FieldProxy.new(
        nil, "all_users", @all_users ? "1" : "0"
      )
      render(Components::ApplicationForm::SelectField.new(
               proxy, collection: all_users_select_options,
                      wrapper_options: { label: false, wrap_class: "mb-0" },
                      data: { action: "change->autosubmit#submit" }
             ))
    end

    def all_users_select_options
      [[:image_reuse_just_yours.t, "0"], [:image_reuse_all_users.t, "1"]]
    end
  end
end
