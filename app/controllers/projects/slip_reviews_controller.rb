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
      review.tidy!
      pagination = review_pagination(review.total)
      rows = review.rows(offset: pagination.from,
                         limit: pagination.num_per_page)
      render(Views::Controllers::Projects::SlipReviews::Index.new(
               project: @project, user: @user, counts: review.counts,
               rows: rows, claims: review.claims_for(rows),
               pagination_data: pagination, page: pagination.number
             ))
    end

    def settle
      item = @project.field_slip_review_items.find_by(id: params[:id])
      act_on(item&.observation_id) { item.settle!(@user) }
      redirect_to_page
    end

    def mark_reviewed
      extract = FieldSlipExtract.find_by(image_id: params[:image_id])
      if on_project?(extract)
        act_on(extract.observation&.id) { extract.mark_reviewed!(@user) }
      end
      redirect_to_page
    end

    def claim
      id = project_observation_id
      warn_claimed(id) if id && !FieldSlipClaim.take(observation_id: id,
                                                     user: @user)
      redirect_to_page
    end

    def release
      FieldSlipClaim.release(observation_id: params[:observation_id],
                             user: @user)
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

    # Acting on a row is an implied claim: refused while someone else
    # holds one, and the row's claim goes with it once done.
    def act_on(observation_id)
      return unless observation_id
      return warn_claimed(observation_id) if held_by_another?(observation_id)

      yield
      FieldSlipClaim.where(observation_id: observation_id).delete_all
    end

    def held_by_another?(observation_id)
      FieldSlipClaim.held_by_others(@user).
        exists?(observation_id: observation_id)
    end

    def warn_claimed(observation_id)
      claim = FieldSlipClaim.holder(observation_id)
      return unless claim

      flash_warning(:field_slip_review_claimed_flash.t(
                      user: claim.user.login, id: observation_id,
                      time: claim.expires_at.strftime("%H:%M")
                    ))
    end

    def project_observation_id
      @project.observations.where(id: params[:observation_id]).pick(:id)
    end

    def on_project?(extract)
      extract && @project.observations.
        joins(:observation_images).
        exists?(observation_images: { image_id: extract.image_id })
    end
  end
end
