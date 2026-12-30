# frozen_string_literal: true

# Action template for `Account::ProfileController#edit` — the user's
# profile edit page: Form (name/location/notes/mailing address plus
# the image slot, in two columns) and the Danger Zone below it.
module Views::Controllers::Account::Profile
  class Edit < Views::FullPageBase
    prop :user, ::User
    prop :purge, _Nilable(::ContentPurge), default: nil
    # Set when this load came from a reuse pick (Images::ReuseController
    # #update redirects here with image_id=) and the user already has
    # an attached image to fall back to -- the form offers a Reset
    # link back to this page with no image_id, so the picked image
    # doesn't become the only way to see the current one again. A
    # user with no image yet has nothing to reset to, so this is
    # always false then.
    prop :show_reset_link, _Boolean, default: false

    def view_template
      container_class(:full)
      add_page_title(:profile_title.t)
      add_context_nav(Tab::Account::ProfileEditActions.new)

      # Spans the Danger Zone too, so the Reuse picker hides that
      # along with the form.
      render(Components::Form::ReusePanelHost.new) do
        render_form
        render(Edit::DangerZone.new(user: @user, purge: @purge))
      end
    end

    private

    def render_form
      render(Form.new(
               @user,
               show_reset_link: @show_reset_link
             ))
    end
  end
end
