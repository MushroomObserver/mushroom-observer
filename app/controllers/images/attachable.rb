# frozen_string_literal: true

module Images
  # Shared "attach an image on any target" mechanics: target
  # resolution, permission, and the association change. Included by
  # `Images::ReuseController`, the reuse-picker's attach-by-id.
  module Attachable
    extend ActiveSupport::Concern

    TARGET_MODELS = {
      "Observation" => ::Observation,
      "GlossaryTerm" => ::GlossaryTerm,
      "User" => ::User,
      "Project" => ::Project
    }.freeze

    # `log_reuse_for` needs an `rss_log` on the target. User has
    # none, so logging is skipped there.
    LOGGABLE_TARGETS = %w[Observation GlossaryTerm Project].freeze

    # A new record has no id yet. Every target's Reuse modal
    # (Components::Form::ImageAddUI) reaches here with no target_id
    # for a record that doesn't exist yet, so a pick can be staged
    # before the record itself is saved.
    NEW_RECORD_TARGETS = %w[Project Observation GlossaryTerm].freeze

    private

    def find_target!(type, id)
      return @user if type == "User"
      return TARGET_MODELS[type].new if
        NEW_RECORD_TARGETS.include?(type) && id.blank?

      model = TARGET_MODELS[type]
      unless model
        head(:not_found)
        return nil
      end

      find_or_goto_index(model, id.to_s)
    end

    # Observation: must have edit permission, except a new,
    # unpersisted one (see NEW_RECORD_TARGETS above), where any
    # logged-in user may pick. User: target_id must match the
    # current user's id. Project: must have edit permission, except
    # the same new-record case. GlossaryTerm: any logged-in user may
    # edit.
    def check_target_permission?(type)
      case type
      when "Observation" then check_observation_permission?
      when "User" then check_profile_permission?
      when "Project" then check_project_permission?
      else true
      end
    end

    def check_observation_permission?
      return true if @target.new_record? || permission!(@target)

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

    # Associates `image` with `@target` and logs the change. Returns
    # whether it succeeded. Only Observation/GlossaryTerm (has-many
    # targets) reach here -- User/Project stage a pick without
    # attaching. Transactional because `add_image` writes the
    # has_many :through join row immediately, not on save, so a
    # rejected `@target.save` must roll that join back too.
    def attach_image_to_target?(image)
      success = false
      ActiveRecord::Base.transaction do
        success = @target.add_image(image) && @target.save
        raise(ActiveRecord::Rollback) unless success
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
