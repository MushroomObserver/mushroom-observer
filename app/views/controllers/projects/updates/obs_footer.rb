# frozen_string_literal: true

# Renders action buttons on a project review page grid box.
# Rendered by `Projects::UpdatesController#index` (the per-obs footer
# inside each grid box).
#
# Each row carries the action its state calls for: Add for an
# Observation waiting to join, Reviewed for one that arrived
# unattended and has had nobody look at it (#5853). Excluding says
# it does not belong, which holds either way; on the excluded list
# only Add is offered, and it un-excludes.
module Views::Controllers::Projects::Updates
  class ObsFooter < Views::Base
    prop :project, ::Project
    prop :obs, ::Observation
    prop :show_excluded, _Boolean
    prop :unreviewed, _Boolean, default: false

    def view_template
      div(id: "update_footer_#{@obs.id}", class: "text-center") do
        if @unreviewed
          render_reviewed_button
        else
          render_add_button
        end
        render_exclude_button unless @show_excluded
      end
    end

    private

    def render_add_button
      Button(
        type: :post,
        name: :add.ti,
        target: add_observation_project_update_path(
          project_id: @project.id, id: @obs.id,
          show_excluded: @show_excluded
        ),
        size: :sm, class: "mx-1"
      )
    end

    def render_reviewed_button
      Button(
        type: :post,
        name: :project_updates_reviewed.t,
        target: review_observation_project_update_path(
          project_id: @project.id, id: @obs.id
        ),
        size: :sm, class: "mx-1"
      )
    end

    def render_exclude_button
      Button(
        type: :post,
        name: :exclude.ti,
        target: exclude_observation_project_update_path(
          project_id: @project.id, id: @obs.id,
          show_excluded: @show_excluded
        ),
        size: :sm, class: "mx-1"
      )
    end
  end
end
