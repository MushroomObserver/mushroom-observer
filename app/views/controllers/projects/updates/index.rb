# frozen_string_literal: true

module Views::Controllers::Projects::Updates
  class Index < Views::FullPageBase
    prop :project, ::Project
    prop :user, ::User
    prop :observations, _Array(::Observation)
    prop :pagination, ::PaginationData
    prop :current_count, Integer
    prop :show_excluded, _Boolean
    # The page lists two kinds of row, so it needs to know which
    # of the listed Observations are members nobody has looked at
    # and how many of each kind there are (#5853).
    prop :unreviewed_ids, _Array(Integer), default: -> { [] }
    prop :unreviewed_count, Integer, default: 0
    prop :candidate_count, Integer, default: 0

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

    # What MO holds and what to do about it, above the grid it
    # describes. iNaturalist's half lives on the External Sites
    # tab, which project admins open now (#5853).
    def render_toolbar
      ContentPadded do
        render_mo_controls
      end
    end

    def render_mo_controls
      div(class: "d-flex justify-content-between " \
                 "align-items-center mb-3 flex-wrap") do
        render_count_and_toggle
        div do
          render_review_all_button
          render_add_all_button
        end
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

    # Nothing waiting to be added is nothing to add, so the button
    # says nothing. The review queue holds members too, which Add
    # All has nothing to say about.
    def render_add_all_button
      return if add_all_count.zero?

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

    # What Add All would act on: the excluded list puts them all
    # back, while the review queue lists members Add All leaves
    # alone alongside the candidates it adds.
    def add_all_count
      return @current_count if @show_excluded

      @candidate_count
    end

    # Clears what is left to look at, which is the other half of
    # what the page lists (#5853).
    def render_review_all_button
      return if @show_excluded || @unreviewed_count.zero?

      Button(
        type: :post,
        name: :project_updates_review_all.t,
        target: review_all_project_updates_path(
          project_id: @project.id
        ),
        class: "mr-2",
        confirm: :project_updates_confirm_review_all.t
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
                     show_excluded: @show_excluded,
                     unreviewed: @unreviewed_ids.include?(obs.id)
                   ))
          end
        end
      end
    end
  end
end
