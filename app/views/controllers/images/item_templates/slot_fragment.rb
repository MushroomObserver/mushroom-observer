# frozen_string_literal: true

module Views::Controllers::Images::ItemTemplates
  # The turbo_stream-replaced content for a single-slot (User/Project)
  # reuse pick -- the Manager plus, when the pick is replacing an image
  # that was already attached, a Reset button to undo it before Save.
  # Kept as a view (rather than built inline in the controller) because
  # the reset button's slot is a block, and a Phlex slot block runs
  # with whatever `self` it closed over, not the component it ends up
  # rendered into -- that has to be a Components::Base subclass, not
  # the plain controller instance.
  class SlotFragment < Views::Base
    prop :target, _Union(::User, ::Project)
    prop :user, ::User
    prop :record_param, _Union(String, Symbol)
    prop :preview_class, String
    prop :crop_hint, _Nilable(String), default: nil
    prop :centered, _Boolean, default: false
    prop :show_reset_link, _Boolean, default: false

    def view_template
      render(Components::Form::ImageAttachment::Manager.new(
               target: @target, user: @user, record_param: @record_param,
               preview_class: @preview_class, crop_hint: @crop_hint,
               centered: @centered
             )) do |ui|
        ui.with_reset_button { render_reset_button } if @show_reset_link
      end
    end

    private

    # Undoes a reuse pick that hasn't been saved -- drops back to the
    # target's edit page with no staged image_id, so the slot shows
    # the current attached image again instead of the picked one
    # staying stuck until Save. Only reachable once a target already
    # had an image to reset to (@show_reset_link), so @target is
    # always persisted here -- an unsaved Project has no image yet.
    def render_reset_button
      Button(type: :get, name: :image_reset_pick.l, target: reset_path,
             size: :sm, show_label: :always)
    end

    def reset_path
      case @target
      when ::User
        edit_account_profile_path
      when ::Project
        project_admin_path(project_id: @target.id)
      end
    end
  end
end
