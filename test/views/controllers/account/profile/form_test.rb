# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Account::Profile
  class FormTest < ComponentTestCase
    # The text half of the profile edit page: name, location, notes,
    # mailing address. Image/upload fields are covered by
    # ImageFieldsFormTest -- they submit under this form's id via
    # `form:`, but render from a separate component.
    def test_user_fields
      user = users(:mary)
      html = render_form(user)

      assert_html(html, "form#account_profile_form" \
                        "[enctype='multipart/form-data']" \
                        "[action='/account/profile']")

      assert_html(html, "input[name='user[name]']")
      assert_html(html, "input[name='user[place_name]']")
      assert_html(html, "textarea[name='user[notes]']")
      assert_html(html, "textarea[name='user[mailing_address]']")

      assert_html(html, "button[type='submit']")
    end

    # Location field is pre-populated from the user's saved location.
    def test_location_prefill
      user = users(:rolf)
      user.location = locations(:burbank)
      user.place_name ||= user.location&.display_name
      html = render_form(user)

      assert_html(html, "input[name='user[place_name]']" \
                        "[value='#{user.location.display_name}']")
    end

    private

    def render_form(user)
      render(Form.new(user))
    end
  end
end
