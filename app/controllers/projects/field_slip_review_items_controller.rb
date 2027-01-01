# frozen_string_literal: true

module Projects
  # A Project admin's Slip Review list (Project::SlipReview): the field
  # slip problems the automatic steps could not settle, and the reads
  # nobody has reviewed. Settling a problem is an update of its item.
  class FieldSlipReviewItemsController < ApplicationController
    include FieldSlipReviewing

    def index
      review = Project::SlipReview.new(@project)
      review.tidy!
      pagination = review_pagination(review.total)
      rows = review.rows(offset: pagination.from,
                         limit: pagination.num_per_page)
      render(Views::Controllers::Projects::FieldSlipReviewItems::Index.new(
               project: @project, user: @user, counts: review.counts,
               rows: rows, claims: review.claims_for(rows),
               pagination_data: pagination, page: pagination.number
             ))
    end

    # Settles the item: the only change this list makes to one.
    def update
      item = @project.field_slip_review_items.find_by(id: params[:id])
      act_on(item&.observation_id) { item.settle!(@user) }
      redirect_to_list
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
  end
end
