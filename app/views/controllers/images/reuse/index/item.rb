# frozen_string_literal: true

# One grid card: thumbnail (no link -- see Components::Image::Base's
# `link:` prop), filename/badge/date/who, and a footer action --
# "Use" for a single-image target on the full page, a Stimulus-staged
# "Use" for any target inside the pane, or a toggling checkbox for a
# multi-select target (see Index::Grid::MULTI_SELECT_TARGETS) inside
# the pane. A multi-select target on a direct full-page visit has no
# carousel to stage into, so it falls back to the same immediate
# "Use" POST a single-image target gets there -- one pick per visit,
# not several.
module Views::Controllers::Images::Reuse
  class Index::Item < Views::Base
    prop :image, ::Image
    prop :target, _Union(::Observation, ::GlossaryTerm, ::User, ::Project)
    prop :user, _Nilable(::User), default: nil
    prop :all_users, _Boolean, default: false
    prop :multi_select, _Boolean, default: false
    prop :pane_mode, _Boolean, default: false
    # Pre-checks the multi-select checkbox when this image is already
    # staged (or already attached) to `@target` -- see Index::Grid.
    prop :checked, _Boolean, default: false

    # `sizing: true` wraps thumbnail+body in `.panel-sizing`, the div
    # grid-table_controller.js measures per row to equalize card
    # heights.
    def view_template
      render(::Components::Grid::Box.new(id: @image.id)) do
        Panel(sizing: true) do |panel|
          panel.with_thumbnail { render_thumbnail }
          panel.with_body { render_body }
          panel.with_footer(classes: footer_classes, data: footer_data) do
            render_action
          end
        end
      end
    end

    private

    # The checkbox's label is the stretched click target (see
    # render_select_checkbox) -- position-relative gives its
    # ::after something to stretch to fill, panel-active gives the
    # same hover affordance as Grid::Box::Footer's identify footer.
    def footer_classes
      return "log-footer text-center" unless checkbox?

      "log-footer text-center panel-active position-relative"
    end

    def footer_data
      return {} unless checkbox?

      { controller: "checkbox-zone", action: "click->checkbox-zone#toggle" }
    end

    # The toggling checkbox needs the pane's carousel to stage into --
    # a direct full-page visit has none, so it falls back to the
    # immediate "Use" POST instead.
    def checkbox?
      @multi_select && @pane_mode
    end

    def render_thumbnail
      InteractiveImage(
        user: @user, image: @image, votes: false, full_width: true,
        show_filename_row: false, extra_classes: "image-to-reuse",
        lazyload: true, link: false
      )
    end

    def render_body
      render_filename_and_badge_row
      render_when_who
    end

    def render_action
      checkbox? ? render_select_checkbox : render_use_button
    end

    def render_filename_and_badge_row
      div(class: "d-flex justify-content-between align-items-center") do
        render(::Components::Image::OriginalFilenameRow.new(image: @image))
        Badge(type: :id, object: @image, size: :lg)
      end
    end

    def render_when_who
      span(class: "nowrap-ellipsis") do
        span { @image.when.web_date }
        if @all_users
          plain(": ")
          Link(type: :user, user: @image.user)
        end
      end
    end

    def render_use_button
      return render_pane_stage_button if @pane_mode

      Button(type: :post, name: :use.ti,
             target: Index::IDForm.attach_path_for(@image.id, @target))
    end

    def render_pane_stage_button
      stage_path = Index::IDForm.stage_path_for(@image.id, @target)
      Button(name: :use.ti,
             data: {
               action: "click->content-pane#stage:prevent",
               "content-pane-url-param": stage_path
             })
    end

    def render_select_checkbox
      proxy = ::Components::ApplicationForm::FieldProxy.new(nil, "image_ids")
      render(::Components::ApplicationForm::CheckboxField.new(
               proxy, wrapper_options: { label: :image_reuse_select.l,
                                         wrap_class: "my-1",
                                         label_class: "stretched-checkbox",
                                         label_row_class:
                                           "justify-content-center" }
             )) do |cb|
        cb.option(@image.id, checked: @checked,
                             data: { action:
                              "change->form-images--reuse-selections#toggle",
                                     checkbox_zone_target: "checkbox" })
      end
    end
  end
end
