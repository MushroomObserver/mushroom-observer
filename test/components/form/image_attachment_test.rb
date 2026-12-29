# frozen_string_literal: true

require "test_helper"

module Form
  class ImageAttachmentTest < ComponentTestCase
    def setup
      super
      @user = users(:rolf)
    end

    def test_no_image_shows_select_button_and_fields
      html = render_ui(image: nil)

      assert_no_html(html, "[data-image-attachment-target='addControls']" \
                           ".d-none")
      assert_html(html,
                  "input[type='file'][name='project[image][file]']")
      assert_html(html, "[data-image-attachment-target='uploadFields']")
    end

    def test_image_hides_add_controls_and_reveals_slots
      image = images(:commercial_inquiry_image)

      html = render_ui(image:) do |ui|
        ui.with_reuse_button { view_context.tag.span("Reuse") }
        ui.with_reset_button { view_context.tag.span("Reset") }
        ui.with_file_field_append { view_context.tag.span("Append") }
      end

      assert_html(html,
                  "[data-image-attachment-target='addControls'].d-none")
      assert_includes(html, "Reuse")
      assert_includes(html, "Reset")
      assert_includes(html, "Append")
      assert_html(html, "span", text: :or.l)
    end

    private

    def render_ui(image:, &block)
      render(
        Components::Form::ImageAttachment.new(
          image:, user: @user, record_param: :project,
          file_field_label: "Upload",
          preview_class: "banner-image-wrap mb-2"
        ), &block
      )
    end
  end
end
