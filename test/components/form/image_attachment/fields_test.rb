# frozen_string_literal: true

require "test_helper"

module Form
  module ImageAttachment
    class FieldsTest < ComponentTestCase
      def setup
        super
        @user = users(:rolf)
      end

      def test_no_image_defaults_from_user
        html = render_fields(image: nil)

        assert_html(html, "[data-image-attachment-target='uploadFields']" \
                          ".d-none")
        assert_html(html,
                    "input[name='project[image][copyright_holder]']" \
                    "[value='#{@user.legal_name}']")
        assert_html(html, "input[name='project[image][when(1i)]']" \
                          "[value='#{Time.zone.now.year}']")
        assert_html(html, "select[name='project[image][license_id]']")
        assert_html(html,
                    "option[value='#{@user.license.id}'][selected]")
        assert_html(html, "textarea[name='project[image][notes]']")
        assert_html(html, "input[name='project[image][original_name]']")
      end

      def test_existing_image_defaults_from_image
        image = images(:rolf_profile_image)
        html = render_fields(image: image)

        assert_no_html(html,
                       "[data-image-attachment-target='uploadFields']" \
                       ".d-none")
        assert_html(html,
                    "input[name='project[image][copyright_holder]']" \
                    "[value='#{image.copyright_holder}']")
        assert_html(html, "input[name='project[image][when(1i)]']" \
                          "[value='#{image.when.year}']")
        assert_html(html,
                    "option[value='#{image.license.id}'][selected]")
      end

      def test_year_only_date_field_hides_day_and_month
        html = render_fields(image: nil)

        assert_html(html, "input[type='hidden']" \
                          "[name='project[image][when(2i)]'][value='1']")
        assert_html(html, "input[type='hidden']" \
                          "[name='project[image][when(3i)]'][value='1']")
      end

      def test_show_notes_false_suppresses_notes_field
        html = render_fields(image: nil, show_notes: false)

        assert_no_html(html, "textarea[name='project[image][notes]']")
      end

      private

      def render_fields(image:, show_notes: true)
        render(Components::Form::ImageAttachment::Fields.new(
                 record_param: :project, image: image, user: @user,
                 show_notes: show_notes
               ))
      end
    end
  end
end
