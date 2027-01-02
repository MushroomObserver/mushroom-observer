# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Account::Profile
  class FormTest < ComponentTestCase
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

    # User without a profile image: the add-image row (select,
    # take-photo, reuse) shows, and the image slot (select/preview/
    # remove, reuse) submits as part of this same form -- not a
    # separate request.
    def test_user_without_image
      user = users(:mary)
      html = render_form(user)

      assert_html(html, "form#account_profile_form " \
                        "input[type='file'][name='user[image][file]']")
      assert_html(html, "input[name='user[image][copyright_holder]']")
      assert_html(html, "input[name='user[image][when(1i)]']")
      assert_html(html, "select[name='user[image][license_id]']")
      assert_html(html, "input[type='hidden'][name='user[image_id]']")
      assert_html(html, "img[data-image-attachment-target='previewImg']" \
                        ".d-none")
      assert_html(html,
                  "[data-image-attachment-target='removeWrapper'].d-none")

      assert_html(html, "input[type='file'][aria-label='#{
        :image_attachment_upload.l}']")
      # Take-photo shares the select button's `name=` -- whichever
      # of the two holds a file is what the controller reads.
      assert_html(html,
                  "input[type='file'][capture='environment']" \
                  "[name='user[image][file]'][aria-label='#{
                    :take_photo.l}']")
      assert_html(
        html,
        "a[data-action='click->content-pane#open:prevent']" \
        "[href$='target_id=#{user.id}&target_type=User']"
      )
      assert_html(html, ".drop-paste-hint")
      # No image yet -- reuse/select are visible from the start.
      assert_no_html(html,
                     "[data-image-attachment-target='addControls'].d-none")
    end

    # User with a profile image: copyright fields prefill from the
    # image, the slot shows it, and Remove is visible.
    def test_user_with_image
      user = users(:rolf)
      image = user.image
      html = render_form(user)

      assert_html(html, "input[name='user[image][copyright_holder]']" \
                        "[value='#{image.copyright_holder}']")
      assert_html(html,
                  "input[name='user[image][when(1i)]']" \
                  "[value='#{image.when.year}']")
      assert_html(html,
                  "input[type='hidden'][name='user[image_id]']" \
                  "[value='#{image.id}']")
      assert_no_html(html,
                     "[data-image-attachment-target='removeWrapper']" \
                     ".d-none")
      # An image is already showing -- reuse/select stay hidden until
      # Remove is clicked (image-attachment_controller.js#remove).
      assert_html(html,
                  "[data-image-attachment-target='addControls'].d-none")
    end

    private

    def render_form(user)
      render(Form.new(user))
    end
  end
end
