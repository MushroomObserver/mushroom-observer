# frozen_string_literal: true

module Projects
  # A Project admin's list of field slip problems the automatic steps
  # could not settle (Project::SlipReview).
  class SlipReviewsController < ApplicationController
    before_action :login_required
    before_action :set_project
    before_action :require_admin

    def index
      render(Views::Controllers::Projects::SlipReviews::Index.new(
               project: @project, user: @user,
               review: Project::SlipReview.new(@project)
             ))
    end

    def settle
      item = @project.field_slip_review_items.find_by(id: params[:id])
      item&.settle!(@user)
      redirect_to(project_slip_reviews_path(@project.id))
    end

    def mark_reviewed
      extract = FieldSlipExtract.find_by(image_id: params[:image_id])
      extract&.mark_reviewed!(@user) if on_project?(extract)
      redirect_to(project_slip_reviews_path(@project.id))
    end

    private

    def set_project
      @project = find_or_goto_index(Project, params[:project_id])
    end

    def require_admin
      return if @project&.is_admin?(@user)

      flash_error(:permission_denied.t)
      redirect_to(project_path(@project)) if @project
    end

    def on_project?(extract)
      extract && @project.observations.
        joins(:observation_images).
        exists?(observation_images: { image_id: extract.image_id })
    end
  end
end
