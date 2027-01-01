# frozen_string_literal: true

module Projects
  # Shared by the controllers behind a Project's Slip Review list: the
  # review items, the slip reads and the claims. All of them are for
  # the Project's admins, and all return to the page of the list the
  # button was on.
  module FieldSlipReviewing
    extend ActiveSupport::Concern

    included do
      before_action :login_required
      before_action :set_project
      before_action :require_admin
    end

    private

    def redirect_to_list
      redirect_to(project_field_slip_review_items_path(
                    @project.id, page: params[:page].presence
                  ))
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
  end
end
