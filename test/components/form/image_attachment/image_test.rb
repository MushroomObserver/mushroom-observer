# frozen_string_literal: true

require "test_helper"

module Form
  module ImageAttachment
    class ImageTest < ComponentTestCase
      def test_no_image_hides_remove_and_shows_empty_message
        html = render_image(image: nil)

        assert_html(html, "img.d-none[data-image-attachment-target=" \
                          "'previewImg']")
        assert_html(html, "[data-image-attachment-target='emptyMessage']",
                    text: :project_current_image_none.l)
        assert_html(html,
                    "[data-image-attachment-target='removeWrapper'].d-none")
      end

      def test_image_reveals_remove_and_reset_button
        image = images(:commercial_inquiry_image)

        html = render_image(image:) do |ui|
          ui.with_reset_button { view_context.tag.span("Reset") }
        end

        assert_html(html, "img[src='#{image.large_url}']")
        assert_no_html(html, "img.d-none")
        assert_html(html,
                    "[data-image-attachment-target='emptyMessage'].d-none")
        assert_no_html(html,
                       "[data-image-attachment-target='removeWrapper']" \
                       ".d-none")
        assert_html(html, "[data-action='image-attachment#remove']")
        assert_html(html, ".top-left", text: "Reset")
      end

      private

      def render_image(image:, &block)
        render(
          Components::Form::ImageAttachment::Image.new(
            image:, preview_class: "banner-image-wrap mb-2"
          ), &block
        )
      end
    end
  end
end
