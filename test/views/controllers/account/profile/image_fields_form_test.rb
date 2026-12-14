# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Account::Profile
  class ImageFieldsFormTest < ComponentTestCase
    def setup
      super
      @license = licenses(:ccby)
      @licenses = License.available_names_and_ids
    end

    # User without a profile image: upload button reads "Upload
    # photo...", and every field submits async, under image[], via a
    # manual fetch to Images::UploadsController#create rather than as
    # part of the page's main Form submission.
    def test_user_without_image
      user = users(:mary)
      html = render_form(user:)

      assert_html(html, "input[type='file'][name='image[upload]']")
      assert_html(html, "input[name='image[copyright_holder]']")
      assert_html(html, "select[name='image[copyright_year]']")
      assert_html(html, "select[name='image[license_id]']")
      assert_html(
        html,
        "[data-action='image-attachment#confirmUpload']" \
        "[data-image-attachment-url-param=" \
        "'#{routes.upload_image_path(target_type: "User",
                                     target_id: user.id)}']"
      )

      assert_html(html, ".file-field", text: "#{:upload_photo.l}...")
      assert_not_includes(html, :upload_new_photo.l)

      assert_html(
        html,
        "a[href='#{routes.images_reuse_path(target_type: "User",
                                            target_id: user.id)}']"
      )
    end

    # User with a profile image: upload button reads "Upload new
    # photo...", and copyright fields prefill from the image.
    def test_user_with_image
      user = users(:rolf)
      image = user.image
      html = render_form(
        user:,
        copyright_holder: image.copyright_holder,
        copyright_year: image.when.year,
        upload_license_id: image.license_id
      )

      assert_html(html, ".file-field", text: "#{:upload_new_photo.l}...")
      assert_not_includes(html, "#{:upload_photo.l}...")

      assert_html(html, "input[name='image[copyright_holder]']" \
                        "[value='#{image.copyright_holder}']")
      assert_html(html,
                  "select[name='image[copyright_year]'] " \
                  "option[value='#{image.when.year}'][selected]")
    end

    private

    def render_form(user:, copyright_holder: "Test User",
                    copyright_year: Time.zone.now.year,
                    upload_license_id: @license.id)
      render(ImageFieldsForm.new(user,
                                 copyright_holder:,
                                 copyright_year:,
                                 licenses: @licenses,
                                 upload_license_id:))
    end
  end
end
