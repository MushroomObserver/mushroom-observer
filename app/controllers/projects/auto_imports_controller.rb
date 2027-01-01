# frozen_string_literal: true

#  ==== Whether iNaturalist imports arrive unattended (#5853)
#
#  confirm_on::  the modal that asks for a fresh count first
#  create::      turns it on and starts the first import
#  confirm_off:: the modal that says what is running
#  destroy::     turns it off, and stops the running import if asked
#
#  Project admins, like the rest of the External Sites tab. MO's own
#  switch is a project setting on the Admin tab, since a project with
#  no external site adds its candidates the same way.
module Projects
  class AutoImportsController < ApplicationController
    before_action :login_required

    # respond_to, rather than a bare render: the modal reaches the
    # page through Turbo, which takes only a response answering as a
    # turbo stream. A Phlex view answers as HTML otherwise, and the
    # modal never arrives.
    def confirm_on
      return unless find_project_site!

      respond_to do |format|
        format.turbo_stream do
          render(Views::Controllers::Projects::AutoImports::ConfirmOn.new(
                   project_site: @site
                 ), layout: false)
        end
      end
    end

    def confirm_off
      return unless find_project_site!

      respond_to do |format|
        format.turbo_stream do
          render(Views::Controllers::Projects::AutoImports::ConfirmOff.new(
                   project_site: @site, running_import: running_import
                 ), layout: false)
        end
      end
    end

    # The count the modal showed is the one this reads: the row
    # refuses the change when it has gone stale past the cap, so a
    # number landing between the modal and the press cannot let an
    # import through that the modal would have refused.
    def create
      return unless find_project_site!

      @site.auto_import = true
      return refuse unless @site.save

      InatAutoImportStartJob.perform_later(@site)
      flash_notice(:project_auto_import_turned_on.t)
      back_to_panel
    end

    # Off first, then the stop: a cycle landing between the two would
    # otherwise clear the cancel flag and carry on importing.
    def destroy
      return unless find_project_site!

      @site.update!(auto_import: false)
      stop_running_import if params[:stop].present?
      flash_notice(:project_auto_import_turned_off.t)
      back_to_panel
    end

    private

    def stop_running_import
      import = running_import
      return unless import

      import.update!(cancel: true)
      flash_notice(:project_auto_import_stopping.t)
    end

    # The record a pass imports through, which it reuses per project.
    def running_import
      @running_import ||= InatImport.automatic_for(@project.id).
                          running.first
    end

    def refuse
      flash_object_errors(@site)
      back_to_panel
    end

    def back_to_panel
      redirect_to(project_external_sites_path(project_id: @project.id))
    end

    def find_project_site!
      @project = Project.safe_find(params[:project_id].to_s) ||
                 flash_error_and_goto_index(Project,
                                            params[:project_id].to_s)
      return nil unless @project
      return nil unless project_admin?

      project_site
    end

    def project_site
      @site = @project.project_external_sites.
              find_by(external_site: ExternalSite.inaturalist)
      return @site if @site

      flash_error(:project_sites_no_inat_row.t)
      back_to_panel
      nil
    end

    def project_admin?
      return true if in_admin_mode? || @project.is_admin?(@user)

      flash_error(:permission_denied.t)
      redirect_to(project_path(@project.id))
      false
    end
  end
end
