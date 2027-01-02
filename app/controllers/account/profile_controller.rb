# frozen_string_literal: true

module Account
  class ProfileController < ApplicationController
    include Images::Uploadable

    before_action :login_required

    def edit
      @user.place_name ||= @user.location&.display_name(@user)
      # A reuse pick redirects here with image_id, staged the same
      # as a fresh upload. Reset drops back with no image_id. A
      # stale or tampered id that doesn't resolve leaves the user's
      # current image alone, rather than clearing it.
      staged_image = Image.safe_find(params[:image_id]) if
        params[:image_id].present?
      @image_id_staged = staged_image.present?
      @show_reset_link = @image_id_staged && @user.image.present?
      @user.image = staged_image if staged_image
      render_edit_view
    end

    def update
      # Captured before reassignment: whether a validation failure's
      # re-render has an existing image to offer Reset back to, and
      # what a stale/tampered image_id should fall back to.
      original_image = @user.image
      @user.image = new_attached_image(:user, current_image: original_image)
      @show_reset_link = @user.image_id_changed? && original_image.present?

      [:name, :notes, :mailing_address].each do |arg|
        val = params[:user][arg].to_s
        @user.send(:"#{arg}=", val) if @user.send(arg).to_s != val
      end

      check_and_maybe_update_user_place_name
      deal_with_possible_profile_changes
    end

    private

    def render_edit_view(status: :ok, **render_opts)
      render(Views::Controllers::Account::Profile::Edit.new(
               user: @user,
               purge: ContentPurge.in_progress_for(target_user: @user),
               show_reset_link: @show_reset_link || false
             ), status: status, **render_opts)
    end

    def check_and_maybe_update_user_place_name
      # Make sure the given location exists before accepting it.
      @place_name = params[:user][:place_name].to_s
      if @place_name.present?
        location = Location.find_by_name_or_reverse_name(@place_name)
        if !location
          @need_location = true
        elsif @user.location != location
          @user.location = location
          @place_name = location.display_name(@user)
        end
      elsif @user.location
        @user.location = nil
      end
    end

    def deal_with_possible_profile_changes
      if !@user.changed?
        persist_image_copyright_edit!
        flash_notice(:runtime_no_changes.t)
        redirect_to(user_path(@user.id))
      elsif !@user.save
        flash_object_errors(@user)
        render_edit_view_invalid and return
      else
        persist_image_copyright_edit!
        maybe_update_location_and_finish
      end
    end

    def maybe_update_location_and_finish
      if @need_location
        flash_notice(:runtime_profile_must_define.t)
        # Explicit `format: :html`: see the matching comment in
        # ObservationsController::Create#redirect_to_next_page.
        redirect_to(new_location_path(where: @place_name, set_user: @user.id,
                                      format: :html))
      else
        flash_notice(:runtime_profile_success.t)
        redirect_to(user_path(@user.id))
      end
    end
  end
end
