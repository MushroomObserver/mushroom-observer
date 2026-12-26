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
          div(data: { controller: "image-attachment" }) do
            render(CurrentImage.new(target: @user))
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
    end
  end
end
