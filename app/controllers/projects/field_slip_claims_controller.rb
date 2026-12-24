# frozen_string_literal: true

module Projects
  # A Project admin's claim on an Observation's Slip Review rows
  # (FieldSlipClaim): taken from the list's Claimed box or by opening a
  # read, let go from the box or the review page.
  class FieldSlipClaimsController < ApplicationController
    include FieldSlipReviewing

    def create
      id = @project.observations.where(id: params[:observation_id]).pick(:id)
      warn_claimed(id) if id && !FieldSlipClaim.take(observation_id: id,
                                                     user: @user)
      redirect_to_list
    end

    # Only a claim the user holds goes; anyone else's is left alone.
    def destroy
      FieldSlipClaim.where(id: params[:id], user_id: @user.id).delete_all
      redirect_to_list
    end
  end
end
