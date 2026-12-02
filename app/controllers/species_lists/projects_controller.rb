# frozen_string_literal: true

module SpeciesLists
  class ProjectsController < ApplicationController
    before_action :login_required

    # ----------------------------
    #  :section: Manage Projects
    # ----------------------------

    def edit
      return unless (@list = find_species_list!)

      if permission!(@list)
        @projects = projects_to_manage
        @object_states = manage_object_states
        @project_states = manage_project_states
        render_edit_view
      else
        redirect_to(species_list_path(@list.id))
      end
    end

    def update
      return unless (@list = find_species_list!)

      if permission!(@list)
        @projects = projects_to_manage
        @object_states = manage_object_states
        @project_states = manage_project_states
        commit_and_redirect
      else
        redirect_to(species_list_path(@list.id))
      end
    end

    ############################################################################

    private

    def projects_to_manage
      # Refetch as a single non-strict_loading query so iteration in
      # `attach_*` / `remove_*` can reach `.observations` / `.images`
      # without lazy-load violations. `@user.projects_member` is an
      # Array (memoized), so `map(&:id)`; `@list.project_ids` uses
      # the rails-generated id reader (loaded-collection-aware).
      ids = @user.projects_member.map(&:id)
      ids += @list.project_ids if @list.user == @user
      Project.where(id: ids.uniq).order(:created_at).to_a
    end

    def manage_object_states
      selected = submitted_param(:objects) || []
      {
        list: selected.include?("list"),
        obs: selected.include?("obs"),
        img: selected.include?("img")
      }
    end

    def manage_project_states
      ids = submitted_param(:project_ids) || []
      states = {}
      @projects.each do |proj|
        states[proj.id] = ids.include?(proj.id.to_s)
      end
      states
    end

    # The form posts under the `species_list_projects[*]` namespace
    # via `FormObject::SpeciesListProjects` /
    # `Views::Controllers::SpeciesLists::Projects::Form`.
    def submitted_param(key)
      params.dig(:species_list_projects, key)
    end

    def commit_and_redirect
      case params[:commit]
      when :attach.ti
        if attach_objects_to_projects
          redirect_to(species_list_path(@list.id)) and return
        end

        flash_warning(:runtime_no_changes.t)
      when :remove.ti
        if remove_objects_from_projects
          redirect_to(species_list_path(@list.id)) and return
        end

        flash_warning(:runtime_no_changes.t)

      else
        flash_error("Invalid submit button: #{params[:commit].inspect}")
      end
      render_edit_view_invalid
    end

    def render_edit_view(status: :ok, **render_opts)
      render(
        Views::Controllers::SpeciesLists::Projects::Edit.new(
          list: @list,
          projects: @projects,
          object_states: @object_states,
          project_states: @project_states
        ),
        status: status,
        **render_opts
      )
    end

    def attach_objects_to_projects
      @any_changes = false
      @projects.each do |proj|
        if @project_states[proj.id]
          if @user.projects_member.exclude?(proj)
            flash_error(:species_list_projects_no_add_to_project.
                           t(proj: proj.title))
          else
            attach_species_list_to_project(proj) if @object_states[:list]
            attach_observations_to_project(proj) if @object_states[:obs]
            attach_images_to_project(proj)       if @object_states[:img]
          end
        end
      end
      @any_changes
    end

    def remove_objects_from_projects
      @any_changes = false
      @projects.each do |proj|
        next unless @project_states[proj.id]

        remove_species_list_from_project(proj) if @object_states[:list]
        remove_observations_from_project(proj) if @object_states[:obs]
        remove_images_from_project(proj)       if @object_states[:img]
      end
      @any_changes
    end

    def attach_species_list_to_project(proj)
      return if @list.projects.include?(proj)

      proj.add_species_list(@list)
      flash_notice(:attached_to_project.
                      t(object: :species_list, project: proj.title))
      @any_changes = true
    end

    def remove_species_list_from_project(proj)
      return unless @list.projects.include?(proj)

      proj.remove_species_list(@list)
      flash_notice(:removed_from_project.
                      t(object: :species_list, project: proj.title))
      @any_changes = true
    end

    def attach_observations_to_project(proj)
      obs = @list.observations.select { |o| permission?(o) }
      obs -= proj.observations
      return unless obs.any?

      proj.add_observations(obs)
      flash_notice(:attached_to_project.
                      t(object: "#{obs.length} #{:observations.l}",
                        project: proj.title))
      @any_changes = true
    end

    def remove_observations_from_project(proj)
      obs = @list.observations.select { |o| permission?(o) }
      unless @user.projects_member.include?(proj)
        obs.select! { |o| o.user == @user }
      end
      obs &= proj.observations
      return unless obs.any?

      proj.remove_observations(obs)
      flash_notice(:removed_from_project.
                      t(object: "#{obs.length} #{:observations.l}",
                        project: proj.title))
      @any_changes = true
    end

    def attach_images_to_project(proj)
      imgs = @list.observations.map(&:images).flatten.uniq.
             select { |i| permission?(i) }
      imgs -= proj.images
      return unless imgs.any?

      proj.add_images(imgs)
      flash_notice(:attached_to_project.
                      t(object: "#{imgs.length} #{:images.l}",
                        project: proj.title))
      @any_changes = true
    end

    def remove_images_from_project(proj)
      imgs = @list.observations.map(&:images).flatten.uniq.
             select { |i| permission?(i) }
      unless @user.projects_member.include?(proj)
        imgs.select! { |i| i.user == @user }
      end
      imgs &= proj.images
      return unless imgs.any?

      proj.remove_images(imgs)
      flash_notice(:removed_from_project.
                      t(object: "#{imgs.length} #{:images.l}",
                        project: proj.title))
      @any_changes = true
    end

    ############################################################################

    # Overrides SharedPrivateMethods#find_species_list! -- this
    # controller also needs each observation's images preloaded;
    # show_includes's default observations tree doesn't carry that.
    def find_species_list!
      SpeciesList.show_includes(observations: [:user, { images: :user }]).
        safe_find(params[:id].to_s) ||
        flash_error_and_goto_index(SpeciesList, params[:id].to_s)
    end

    include SpeciesLists::SharedPrivateMethods # shared private methods
  end
end
