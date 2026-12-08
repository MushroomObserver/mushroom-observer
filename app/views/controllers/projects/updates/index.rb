# frozen_string_literal: true

module Views::Controllers::Projects::Updates
  class Index < Views::FullPageBase
    prop :project, ::Project
    prop :user, ::User
    prop :observations, _Array(::Observation)
    prop :pagination, ::PaginationData
    prop :current_count, Integer
    prop :show_excluded, _Boolean
    # Both nil unless the project has an iNat row it may import from,
    # which is the only case with a count to show.
    prop :inat_site, _Nilable(::ProjectExternalSite), default: nil
    prop :inat_candidates,
         _Nilable(::Inat::CandidateCount::Candidates), default: nil

    # `results:` bundles three values the controller computes
    # together (see Projects::UpdatesController#build_index_results)
    # -- split them into individual props here so callers still pass
    # one hash.
    def initialize(results:, **)
      super(observations: results[:observations],
            pagination: results[:pagination],
            current_count: results[:current_count],
            **)
    end

    def view_template
      add_project_banner(@project)
      container_class(:full)
      add_page_title(:project_updates_title.t)
      add_pagination(@pagination)

      render_toolbar
      PaginatedResults do
        render_grid
      end
    end

    private

    # Each side of the page in one place: what iNaturalist holds and
    # what to do about it, then what MO holds and what to do about that,
    # above the grid the second set describes.
    def render_toolbar
      ContentPadded do
        render_inat_panel
        render_mo_controls
      end
    end

    def render_inat_panel
      return unless @inat_site && @inat_candidates

      render(InatPanel.new(project: @project,
                           project_site: @inat_site,
                           candidates: @inat_candidates))
    end

    def render_mo_controls
      div(class: "d-flex justify-content-between " \
                 "align-items-center mb-3 flex-wrap") do
        render_count_and_toggle
        div { render_add_all_button }
      end
    end

    def render_count_and_toggle
      div(class: "d-flex align-items-center") do
        span(id: "project_updates_count", class: "mr-3") do
          plain(count_label)
        end
        render(ExcludedToggleForm.new(
                 project: @project, show_excluded: @show_excluded
               ))
      end
    end

    def count_label
      count_label_key.t(count: @current_count)
    end

    def count_label_key
      return :project_updates_excluded_count if @show_excluded

      :project_updates_count
    end

    # Nothing listed is nothing to add, so the button says nothing.
    def render_add_all_button
      return if @current_count.zero?

      Button(
        type: :post,
        name: :project_updates_add_all.t,
        target: add_all_project_updates_path(
          project_id: @project.id,
          show_excluded: @show_excluded
        ),
        confirm: :project_updates_confirm_add_all.t
      )
    end

    def render_grid
      Grid() do
        @observations.each do |obs|
          render(Components::Grid::Box.new(
                   user: @user, object: obs
                 )) do
            render(Views::Controllers::Projects::Updates::ObsFooter.new(
                     project: @project, obs: obs,
                     show_excluded: @show_excluded
                   ))
          end
        end
      end
    end
  end
end
