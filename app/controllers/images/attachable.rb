# frozen_string_literal: true

module Images
  # Shared "attach an image on any target" mechanics -- target
  # resolution, permission, and the association change -- included by
  # `Images::ReuseController` (the reuse-picker's attach-by-id).
  module Attachable
    extend ActiveSupport::Concern

    TARGET_MODELS = {
      "Observation" => ::Observation,
      "GlossaryTerm" => ::GlossaryTerm,
      "User" => ::User,
      "Project" => ::Project
    }.freeze

    # Has-many (`add_image`/`remove_image`) vs belongs-to
    # (`image=`) targets -- picks which generic attach method below
    # applies.
    HAS_MANY_TARGETS = %w[Observation GlossaryTerm].freeze

    # `log_reuse_for` (`AbstractModel#log`) needs the target to have
    # an `rss_log` -- Observation, GlossaryTerm, and Project all do;
    # User doesn't, so logging is skipped there.
    LOGGABLE_TARGETS = %w[Observation GlossaryTerm Project].freeze

    private

    # A new project has no id yet -- the reuse picker reaches here
    # with target_type: "Project" and no target_id (see
    # Tab::Project::ReuseImage#path), picking for a project that
    # doesn't exist yet rather than an existing one.
    def find_target!(type, id)
      return @user if type == "User"
      return ::Project.new if type == "Project" && id.blank?

      model = TARGET_MODELS[type]
      unless model
        head(:not_found)
        return nil
      end

      find_or_goto_index(model, id.to_s)
    end

    # Observation: must have edit permission. User: target_id must
    # match the current user's id. Project: must have edit permission
    # (same check `ProjectsController#update` uses) -- unless it's the
    # new-project case above, where any logged-in user may pick.
    # GlossaryTerm: any logged-in user may edit.
    def check_target_permission?(type)
      case type
      when "Observation" then check_observation_permission?
      when "User" then check_profile_permission?
      when "Project" then check_project_permission?
      else true
      end
    end

    def check_observation_permission?
      return true if permission!(@target)

      redirect_to(permanent_observation_path(id: @target.id))
      false
    end

    def check_profile_permission?
      return true if User.safe_find(params[:target_id]) == @user

      redirect_to(edit_account_profile_path)
      false
    end

    def check_project_permission?
      return true if @target.new_record? || permission!(@target)

      redirect_to(project_path(@target.id))
      false
    end

    # Associates `image` with `@target`, plus the logging every
    # target type wants. Returns whether it succeeded, so a caller
    # whose target can reject the change (GlossaryTerm's validations)
    # can still flash/report that. `Observation#add_image` already
    # saves internally; the extra `@target.save` is then a no-op --
    # `GlossaryTerm#add_image` doesn't save by itself, so it's load-
    # bearing there.
    def attach_image_to_target?(image)
      success = if HAS_MANY_TARGETS.include?(params[:target_type])
                  @target.add_image(image) && @target.save
                else
                  @target.update(image: image)
                end
      return false unless success

      log_image_change(image, :log_reuse_for)
      true
    end

    def log_image_change(image, method)
      return unless LOGGABLE_TARGETS.include?(params[:target_type])

      image.current_user = @user
      image.send(method, @target)
    end
  end
end
