# frozen_string_literal: true

module Projects
  # The Analytics tab: counts of how well a Project's Occurrences are
  # documented, each linking to the Observations behind it.
  class AnalyticsController < ApplicationController
    before_action :login_required

    def index
      return unless find_project!

      render(Views::Controllers::Projects::Analytics::Index.new(
               project: @project,
               analytics: Project::Analytics.new(@project)
             ))
    end

    private

    def find_project!
      @project = find_or_goto_index(Project, params[:project_id].to_s)
    end
  end
end
