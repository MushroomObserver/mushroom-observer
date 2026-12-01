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

    # User/species-list checklists show the standard index filter
    # caption ("created by: Nathan Wilson", etc.) instead of a
    # heading. Project checklists have the banner to name them, and
    # site-wide renders no heading or caption.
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
    # the visible title bar on every index action, so the first
    # add_page_title argument here does not render.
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

    def checklist_show_title
      user = @context.show_user
      list = @context.species_list
      if user
        :checklist_for_user_title.t(user: user.legal_name)
      elsif list
        :checklist_for_species_list_title.t(list: list.title)
      else
        :checklist_for_site_title.t
      end
    end

    def render_target_names_widget
      ContentPadded do
        render(Views::Controllers::Projects::TargetNames::Form.new(
                 project: @context.project
               ))
      end
    end
  end
end
