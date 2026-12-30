# frozen_string_literal: true

module Views::Controllers::Projects::Admin
  # Admin tab default landing (Details sub-tab). Renders the
  # project edit form for in-place edits, plus a Danger Zone
  # section with the Delete Project action. Sub-tabs sit above
  # the form so the user can swap to Members or Aliases without
  # leaving the Admin context.
  class Show < Views::FullPageBase
    prop :project, ::Project
    prop :user, ::User
    prop :dates_any, _Boolean
    prop :dubious_where_reasons, _Nilable(_Array(_Tuple(Symbol, Hash))),
         default: nil
    prop :raw_place_name, _Nilable(String), default: nil
    prop :show_reset_link, _Boolean, default: false

    def view_template
      render_page_chrome

      # The page itself is full-width so the Reuse picker, a sibling
      # of this Container, can render full-width too -- the text
      # width limit applies just to the form + Danger Zone here.
      render(Components::Form::ReusePanelHost.new) do
        Container(width: :text) do
          render_form
          render_danger_zone
        end
      end
    end

    private

    def render_page_chrome
      add_project_banner(@project)
      add_page_title(:show_project_admin_title.l)
      container_class(:full)
      content_padding(:no_panels)
    end

    def render_form
      render(Views::Controllers::Projects::Form.new(
               @project,
               enctype: "multipart/form-data",
               dates_any: @dates_any,
               dirty_form: true,
               dubious_where_reasons: @dubious_where_reasons,
               raw_place_name: @raw_place_name,
               user: @user,
               show_reset_link: @show_reset_link
             ))
    end

    def render_danger_zone
      Panel(
        variant: :danger, class: "mt-4",
        id: "project_danger_zone"
      ) do |panel|
        panel.with_heading do
          strong { plain(:show_project_admin_danger_zone.l) }
        end
        panel.with_body { render_destroy }
      end
    end

    def render_destroy
      p { plain(:show_project_admin_destroy_help.l) }
      Button(
        type: :delete,
        target: @project,
        name: :destroy_object.t(type: :project),
        size: :lg
      )
    end
  end
end
