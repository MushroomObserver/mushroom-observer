# frozen_string_literal: true

# Phlex view for the checklist page.
module Views::Controllers::Checklists
  class Index < Views::FullPageBase
    prop :data, ::Checklist
    prop :context, ::Views::Controllers::Checklists::Context
    # Project checklist backing the "Missing Taxa" panel on a
    # species-list checklist with project context.
    prop :project_data, _Nilable(::Checklist), default: nil

    def view_template
      render_page_chrome

      render_target_names_widget if @context.admin?
      # Sibling reference in the `Views::Controllers::Checklists`
      # module — resolves to `Checklists::Contents`.
      render(Contents.new(data: @data, context: @context,
                          project_data: @project_data))
    end

    private

    def render_page_chrome
      container_class(:full)
      content_padding(:panels)
      add_project_banner(@context.project) if @context.project
      add_checklist_title
      add_checklist_filters
      return if @context.logged_out

      list = @context.species_list
      add_context_nav(
        Tab::Checklist::ShowActions.new(
          user: @context.show_user, list: list,
          permission: list ? permission?(list) : false
        )
      )
    end

    # The index filter caption stands in for a heading on a
    # user/species-list checklist. Project checklists have the
    # banner; site-wide has neither.
    def add_checklist_filters
      query = checklist_filter_query
      return unless query

      add_query_filters(query)
    end

    def checklist_filter_query
      if @context.show_user
        Query.lookup_and_save(:Observation, by_users: @context.show_user)
      elsif @context.species_list
        Query.lookup_and_save(:Observation,
                              species_lists: @context.species_list)
      end
    end

    # Sets the document title tag only -- Header::PageTitle suppresses
    # the title bar on every index action.
    def add_checklist_title
      if project_checklist?
        add_page_title("", :checklist_for_project_title.l(
                             project: @context.project.title
                           ))
      else
        add_page_title(checklist_show_title)
      end
    end

    # Not `@context.project`: a `project` param sets it on any checklist.
    def project_checklist?
      @data.is_a?(::Checklist::ForProject)
    end

    # Reached only for ForUser/ForSpeciesList -- project_checklist?
    # handles ForProject above, and the controller redirects every
    # unscoped (site-wide) request before this view renders.
    def checklist_show_title
      user = @context.show_user
      if user
        :checklist_for_user_title.t(user: user.legal_name)
      else
        :checklist_for_species_list_title.t(list: @context.species_list.title)
      end
    end

    def render_target_names_widget
      ContentPadded do
        render(Views::Controllers::Projects::TargetNames::Form.new(
                 project: @context.project,
                 class!: "mb-0 project-target-widget"
               ))
      end
    end
  end
end
