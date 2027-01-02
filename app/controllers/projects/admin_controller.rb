# frozen_string_literal: true

# Admin tab landing page for a project. Renders the project edit
# form (Details sub-tab) plus a Danger Zone section with the Delete
# Project action. Project-admins only.
module Projects
  class AdminController < ApplicationController
    before_action :login_required

    def show
      return unless find_project!
      return must_be_project_admin!(@project.id) unless
        @project.is_admin?(@user)

      stage_reused_image
      compute_form_ivars
      render(Views::Controllers::Projects::Admin::Show.new(
               project: @project, user: @user,
               dates_any: @project_dates_any,
               show_reset_link: @show_reset_link
             ))
    end

    private

    def find_project!
      @project = Project.safe_find(params[:project_id].to_s) ||
                 flash_error_and_goto_index(Project, params[:project_id].to_s)
    end

    def must_be_project_admin!(id)
      flash_error(:change_member_status_denied.t)
      redirect_to(project_path(id))
    end

    # A reuse pick redirects here with image_id, staged the same as
    # a fresh upload. Reset drops back with no image_id. A stale or
    # tampered id that doesn't resolve leaves the project's current
    # image alone, rather than clearing it.
    def stage_reused_image
      staged_image = Image.safe_find(params[:image_id]) if
        params[:image_id].present?
      @image_id_staged = staged_image.present?
      @show_reset_link = @image_id_staged && @project.image.present?
      @project.image = staged_image if staged_image
    end

    # Mirror the ivars and helpers ProjectsController#edit sets up so
    # the embedded ProjectForm has everything it expects.
    def compute_form_ivars
      @start_date_fixed = @project.start_date.present?
      @end_date_fixed = @project.end_date.present?
      @project_dates_any = !@start_date_fixed && !@end_date_fixed
    end
  end
end
