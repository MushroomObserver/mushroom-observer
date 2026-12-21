# frozen_string_literal: true

module Projects
  # A Project admin's list of field slip problems the automatic steps
  # could not settle (Project::SlipReview).
  class SlipReviewsController < ApplicationController
    before_action :login_required
    before_action :set_project
    before_action :require_admin

    def index
      review = Project::SlipReview.new(@project)
      pagination = review_pagination(review.total)
      render(Views::Controllers::Projects::SlipReviews::Index.new(
               project: @project, user: @user, counts: review.counts,
               rows: review.rows(offset: pagination.from,
                                 limit: pagination.num_per_page),
               pagination_data: pagination, page: pagination.number
             ))
    end

    def settle
      item = @project.field_slip_review_items.find_by(id: params[:id])
      item&.settle!(@user)
      redirect_to_page
    end

    def mark_reviewed
      extract = FieldSlipExtract.find_by(image_id: params[:image_id])
      extract&.mark_reviewed!(@user) if on_project?(extract)
      redirect_to_page
    end

    private

    # Settling the last row of the last page would otherwise land on an
    # empty page, so a page past the end shows the last one.
    def review_pagination(total)
      pagination = number_pagination_data
      pagination.num_total = total
      pagination.number = [pagination.number, pagination.num_pages].min
      pagination
    end

    # Back to the page the button was on.
    def redirect_to_page
      redirect_to(project_slip_reviews_path(@project.id,
                                            page: params[:page].presence))
    end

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
