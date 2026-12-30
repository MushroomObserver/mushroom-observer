# frozen_string_literal: true

module Views::Controllers::Projects
  # Phlex view for the new project form page.
  class New < Views::FullPageBase
    prop :project, ::Project
    prop :user, ::User
    prop :dates_any, _Boolean
    prop :dubious_where_reasons, _Nilable(_Array(_Tuple(Symbol, Hash))),
         default: nil
    prop :raw_place_name, _Nilable(String), default: nil
    prop :show_reset_link, _Boolean, default: false

    def view_template
      add_new_title(:create_object, :project)
      add_context_nav(::Tab::Project::FormNew.new)
      container_class(:full)

      # The page itself is full-width so the Reuse picker, a sibling
      # of this Container, can render full-width too -- the text
      # width limit applies just to the form here.
      render(Components::Form::ReusePanelHost.new) do
        Container(width: :text) do
          render(Views::Controllers::Projects::Form.new(
                   @project,
                   enctype: "multipart/form-data",
                   dates_any: @dates_any,
                   user: @user,
                   dubious_where_reasons: @dubious_where_reasons,
                   raw_place_name: @raw_place_name,
                   show_reset_link: @show_reset_link
                 ))
        end
      end
    end
  end
end
