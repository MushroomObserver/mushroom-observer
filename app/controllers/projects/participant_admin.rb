# frozen_string_literal: true

module Projects
  # Shared by a Project's Participants tab and its collector review
  # pages, all for the Project's admins.
  module ParticipantAdmin
    extend ActiveSupport::Concern

    included do
      before_action :login_required
      before_action :find_project!
      before_action :require_admin!
    end

    private

    def find_project!
      @project = find_or_goto_index(Project, params[:project_id].to_s)
    end

    def require_admin!
      return if @project.is_admin?(@user) || in_admin_mode?

      flash_error(:permission_denied.t)
      redirect_to(project_path(@project.id))
    end

    def position_param
      params.permit(:n)[:n]
    end
  end
end
