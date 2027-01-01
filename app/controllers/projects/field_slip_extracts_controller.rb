# frozen_string_literal: true

module Projects
  # Marks a slip read reviewed from a Project's Slip Review list. The
  # review page itself saves through Images::FieldSlipExtractsController.
  class FieldSlipExtractsController < ApplicationController
    include FieldSlipReviewing

    def update
      extract = FieldSlipExtract.find_by(id: params[:id])
      if on_project?(extract)
        act_on(extract.observation&.id) { extract.mark_reviewed!(@user) }
      end
      redirect_to_list
    end

    private

    def on_project?(extract)
      extract && @project.observations.
        joins(:observation_images).
        exists?(observation_images: { image_id: extract.image_id })
    end
  end
end
