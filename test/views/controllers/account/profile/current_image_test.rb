# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Account::Profile
  class CurrentImageTest < ComponentTestCase
    def test_user_with_image
      user = users(:rolf)
      html = render_current_image(user)

      assert_html(html, "##{CurrentImage::TARGET_ID}")
      assert_html(
        html,
        "[data-action='image-attachment#remove']" \
        "[data-image-attachment-url-param=" \
        "'#{routes.detach_image_path(user.image.id, target_type: "User",
                                                    target_id: user.id)}']"
      )
    end

    def test_user_without_image
      user = users(:mary)
      user.update!(image: nil)
      html = render_current_image(user)

      assert_html(html, "##{CurrentImage::TARGET_ID}")
      assert_no_html(html, "[data-action='image-attachment#remove']")
    end

    private

    def render_current_image(user)
      render(CurrentImage.new(target: user))
    end
  end
end
