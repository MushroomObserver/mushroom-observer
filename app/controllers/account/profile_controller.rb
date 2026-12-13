# frozen_string_literal: true

module Account
  class ProfileController < ApplicationController
    before_action :login_required

    def edit
      @user.place_name ||= @user.location&.display_name(@user)
      set_image_upload_ivars
      render_edit_view
    end

    def update
      set_image_upload_ivars

      [:name, :notes, :mailing_address].each do |arg|
        val = params[:user][arg].to_s
        @user.send(:"#{arg}=", val) if @user.send(arg).to_s != val
      end

      check_and_maybe_update_user_place_name
      upload_image_if_present
      deal_with_possible_profile_changes
    end

    private

    # Backfills `@licenses` plus the image-upload-field defaults
    # (`@copyright_holder`, `@copyright_year`, `@upload_license_id`).
    # Both `edit` and `update` need them so the Phlex Edit view
    # renders on the failure path too.
    def set_image_upload_ivars
      @licenses = License.available_names_and_ids(@user.license)
      if @user.image
        @copyright_holder  = @user.image.copyright_holder
        @copyright_year    = @user.image.when.year
        @upload_license_id = @user.image.license.id
      else
        @copyright_holder  = @user.legal_name
        @copyright_year    = Time.zone.now.year
        @upload_license_id = @user&.license&.id
      end
    end

    def render_edit_view(status: :ok, **render_opts)
      render(Views::Controllers::Account::Profile::Edit.new(
               user: @user,
               copyright_holder: @copyright_holder,
               copyright_year: @copyright_year,
               licenses: @licenses,
               upload_license_id: @upload_license_id,
               purge: ContentPurge.in_progress_for(target_user: @user)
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

    def upload_image_if_present
      # Check if we need to upload an image.
      image_params = params[:user][:image]
      upload = image_params&.dig(:upload)
      return if upload.blank?

      image = upload_image(
        image: upload,
        user: @user,
        when: Date.parse("#{image_params[:copyright_year]}0101"),
        copyright_holder: image_params[:copyright_holder],
        license: License.safe_find(image_params[:license_id])
      )
      return unless image

      @user.image = image
    end

    def deal_with_possible_profile_changes
      if !@user.changed?
        flash_notice(:runtime_no_changes.t)
        redirect_to(user_path(@user.id))
      elsif !@user.save
        flash_object_errors(@user)
        render_edit_view_invalid and return
      else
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
