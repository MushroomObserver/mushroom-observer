# frozen_string_literal: true

# Action template for `Account::ProfileController#edit` — the user's
# profile edit page. Two columns: name/location/notes/mailing address
# plus the Danger Zone on the left, the current profile image plus
# the image-related fields (upload, reuse, copyright/license) on the
# right. Both columns submit together as one request -- see Form and
# ImageFieldsForm.
#
module Views::Controllers::Account::Profile
  class Edit < Views::FullPageBase
    prop :user, ::User
    prop :copyright_holder, _Nilable(String)
    prop :copyright_year, Integer
    prop :licenses, _Array(Array)
    prop :upload_license_id, _Nilable(Integer)
    prop :purge, _Nilable(::ContentPurge), default: nil

    def view_template
      container_class(:full)
      add_page_title(:profile_title.t)
      add_context_nav(Tab::Account::ProfileEditActions.new)

      Row do
        Column(xs: 12, sm: 6) do
          render_form
          render(Edit::DangerZone.new(user: @user, purge: @purge))
        end
        Column(xs: 12, sm: 6) { render_image_column }
      end
    end

    private

    def render_form
      render(Form.new(@user))
    end

    def render_image_column
      Panel() do |panel|
        panel.with_body do
          div(class: "text-center") { render_current_image } if @user.image
          render(ImageFieldsForm.new(
                   @user,
                   copyright_holder: @copyright_holder,
                   copyright_year: @copyright_year,
                   licenses: @licenses,
                   upload_license_id: @upload_license_id
                 ))
        end
      end
    end

    def render_current_image
      div(class: "position-relative d-inline-block mb-3") do
        InteractiveImage(user: @user, image: @user.image, votes: false)
        div(class: "top-right p-card") { render_remove_image_button }
      end
    end

    def render_remove_image_button
      Button(
        type: :put,
        name: :remove_photo.l,
        icon: :remove,
        icon_class: "text-danger",
        icon_position: :after,
        show_label: :always,
        size: :sm,
        target: account_profile_remove_image_path,
        confirm: :are_you_sure.l
      )
    end
  end
end
