# frozen_string_literal: true

module Projects
  class AliasesController < ApplicationController
    # The last one present wins when the form gives no target type.
    TARGET_FIELDS = [:participant_id, :location_id, :user_id].freeze

    before_action :login_required
    before_action :set_project_alias, only: [:show, :edit, :update, :destroy]
    before_action :must_be_admin!, only: [:edit, :update, :destroy]
    before_action :must_be_admin_to_create!, only: [:new, :create]

    # NOTE: this loads every alias unpaginated. If a project's alias
    # list grows large enough to matter, give ProjectAlias a Query
    # class (query_attr(:project, Project)) and paginate through it.
    def index
      @project = Project.find(params[:project_id])
      @project_aliases = ProjectAlias.index_includes.
                         where(project: @project).order(name: :asc).to_a
      respond_to do |format|
        format.html do
          render(Views::Controllers::Projects::Aliases::Index.new(
                   project: @project,
                   project_aliases: @project_aliases
                 ))
        end
      end
    end

    def show
      @project = @project_alias.project
      respond_to do |format|
        format.html do
          render(Views::Controllers::Projects::Aliases::Show.new(
                   project: @project,
                   project_alias: @project_alias
                 ))
        end
      end
    end

    def new
      params.require(:project_id)
      new_params = params.permit(:project_id, :target_type, :target_id)
      @project_alias = ProjectAlias.new(new_params)
      @project = @project_alias.project

      respond_to do |format|
        format.turbo_stream { render_modal_project_alias_form }
        format.html { render_new_view }
      end
    end

    def edit
      @project = @project_alias.project
      respond_to do |format|
        format.turbo_stream { render_modal_project_alias_form }
        format.html { render_edit_view }
      end
    end

    def create
      @project_alias = ProjectAlias.new(
        project_alias_params.merge(project_id: params[:project_id])
      )
      @project = @project_alias.project
      err = resolve_verify_target_error(
        @project_alias.verify_target(params[:project_alias][:term])
      )
      if err.nil? && @project_alias.save
        render_project_alias_created
      else
        flash_and_reload(:new, error: err)
      end
    end

    def render_project_alias_created
      if modal_submission?(:project_alias)
        render_project_alias_target_change(@project_alias.project)
      else
        project_aliases_redirect(@project_alias.project_id)
      end
    end

    # ProjectAlias#verify_target returns an unresolved [tag, args]
    # pair (or nil) so a render-facing concern doesn't live on the
    # model -- resolve it here before it gets flashed.
    def resolve_verify_target_error(tag_and_args)
      return nil unless tag_and_args

      tag, args = tag_and_args
      tag.t(**args)
    end

    def flash_and_reload(action, error: false)
      flash_error(error) if error
      flash_object_errors(@project_alias)
      if modal_submission?(:project_alias)
        reload_modal_project_alias_form
      else
        send(:"render_#{action}_view_invalid")
      end
    end

    def update
      @project = @project_alias.project
      if @project_alias.update(project_alias_params)
        if modal_submission?(:project_alias)
          render_project_alias_target_change(@project_alias.project)
        else
          redirect_to_project_aliases
        end
      else
        flash_and_reload(:edit)
      end
    end

    def destroy
      project = @project_alias.project
      # Refetch fresh (non-strict_loading) for the destroy cascade.
      ProjectAlias.find(@project_alias.id).destroy
      if modal_submission?(:project_alias)
        render_project_alias_target_change(project)
      else
        redirect_to(project_aliases_path(project_id: project&.id),
                    notice: :project_alias_destroyed.t)
      end
    end

    private

    def render_new_view(status: :ok, **render_opts)
      render(Views::Controllers::Projects::Aliases::New.new(
               project_alias: @project_alias,
               project: @project, user: @user
             ),
             status: status, **render_opts)
    end

    def render_edit_view(status: :ok, **render_opts)
      render(Views::Controllers::Projects::Aliases::Edit.new(
               project_alias: @project_alias,
               project: @project, user: @user
             ),
             status: status, **render_opts)
    end

    def redirect_to_project_aliases
      redirect_to(project_aliases_path(
                    project_id: @project_alias.project_id
                  ),
                  notice: :project_alias_updated.t)
    end

    # Replaces the target widget and the aliases table, then closes
    # and removes the modal. Emits four turbo_stream actions.
    def render_project_alias_target_change(project)
      project_aliases = project.aliases.includes(:target).order(name: :asc).
                        to_a
      render(turbo_stream: [
               replace_target_alias_widget,
               replace_aliases_table(project_aliases),
               turbo_stream.close_modal(target_change_modal_id),
               turbo_stream.remove(target_change_modal_id)
             ])
    end

    def replace_target_alias_widget
      turbo_stream.replace(
        "target_project_alias_#{@project_alias.target_id}",
        view_context.render(Views::Controllers::Projects::Aliases::Widget.new(
                              project: @project_alias.project,
                              target: @project_alias.target
                            ))
      )
    end

    def replace_aliases_table(project_aliases)
      turbo_stream.replace(
        Views::Controllers::Projects::Aliases::Table::TABLE_ID,
        view_context.render(Views::Controllers::Projects::Aliases::Table.new(
                              project_aliases: project_aliases
                            ))
      )
    end

    # The update action replaces the per-alias modal
    # (`modal_project_alias_<id>`); create / destroy use the shared
    # `modal_project_alias` id.
    def target_change_modal_id
      if action_name == "update"
        "modal_project_alias_#{@project_alias.id}"
      else
        "modal_project_alias"
      end
    end

    def render_modal_project_alias_form
      render(Components::Modal.new(
               type: :turbo_form,
               identifier: modal_identifier,
               title: modal_title,
               user: @user,
               model: @project_alias,
               form_locals: { user: @user }
             ), layout: false) and return
    end

    def reload_modal_project_alias_form
      render_modal_form_reload(
        identifier: modal_identifier,
        form_locals: { model: @project_alias, user: @user }
      ) and return true
    end

    def modal_identifier
      case action_name
      when "new", "create"
        "project_alias"
      when "edit", "update"
        "project_alias_#{@project_alias.id}"
      end
    end

    def modal_title
      case action_name
      when "new", "create"
        :project_alias_new.l
      when "edit", "update"
        :project_alias_edit.l(name: @project_alias.name)
      end
    end

    def project_aliases_redirect(project_id)
      redirect_to(project_aliases_path(project_id:),
                  notice: :project_alias_created.t)
    end

    def set_project_alias
      @project_alias = ProjectAlias.show_includes.find(params[:id])
    end

    def must_be_admin!
      deny_unless_admin!(@project_alias.project)
    end

    # `new`/`create` have no `@project_alias` yet (it's being built
    # from `params[:project_id]`) -- resolve the Project directly.
    def must_be_admin_to_create!
      deny_unless_admin!(Project.find(params[:project_id]))
    end

    def deny_unless_admin!(project)
      return if project.is_admin?(@user) || in_admin_mode?

      flash_error(:project_alias_must_be_admin.t)
      redirect_to(project_aliases_path(project_id: project.id))
    end

    # `project_id` is deliberately not permitted here: `update` must
    # not let a request reassign an alias to a different project --
    # `must_be_admin!` only authorizes against the alias's current
    # project, so a permitted `project_id` would let an admin of
    # project A move an alias into project B without being an admin
    # there. `create` gets its `project_id` from the already-
    # authorized top-level route param instead (see `#create`).
    # Each autocompleter submits its own *_id; the one matching the
    # target type becomes target_id. Mapping it in the model instead
    # would have AbstractModel.set_user_and_autolog set user_id.
    def project_alias_params
      result = params.require(:project_alias).
               permit(:name, :target_type, :target_id, *TARGET_FIELDS)
      fields = TARGET_FIELDS.select { |field| result.include?(field) }
      chosen = fields.find do |field|
        field == :"#{result[:target_type].to_s.downcase}_id"
      end || fields.last
      result[:target_id] = result[chosen] if chosen
      fields.each { |field| result.delete(field) }
      result
    end
  end
end
