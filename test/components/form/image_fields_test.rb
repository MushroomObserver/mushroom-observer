# frozen_string_literal: true

require "test_helper"

module Form
  class ImageFieldsTest < ComponentTestCase
    def setup
      super
      @user = users(:rolf)
    end

    def test_no_image_defaults_from_user
      html = render_fields(image: nil)

      assert_html(html, "input[name='test[copyright_holder]']" \
                        "[value='#{@user.legal_name}']")
      assert_html(html, "select[name='test[license_id]']")
      assert_html(html, "option[value='#{@user.license.id}'][selected]")
      assert_html(html, "textarea[name='test[notes]']")
    end

    def test_existing_image_defaults_from_image
      image = images(:rolf_profile_image)
      html = render_fields(image: image)

      assert_html(html, "input[name='test[copyright_holder]']" \
                        "[value='#{image.copyright_holder}']")
      assert_html(html, "option[value='#{image.license.id}'][selected]")
    end

    def test_year_only_renders_hidden_day_and_month
      html = render_fields(image: nil, year_only: true)

      assert_html(html, "input[type='hidden'][name='test[when(2i)]']" \
                        "[value='1']")
      assert_html(html, "input[type='hidden'][name='test[when(3i)]']" \
                        "[value='1']")
      assert_html(html, "input[name='test[when(1i)]']")
    end

    def test_full_date_renders_day_month_year_selects
      html = render_fields(image: nil, year_only: false)

      assert_html(html, "select[name='test[when(2i)]']")
      assert_html(html, "select[name='test[when(3i)]']")
    end

    def test_show_original_name_false_by_default
      html = render_fields(image: nil)

      assert_no_html(html, "input[name='test[original_name]']")
    end

    def test_show_original_name_true_renders_field
      html = render_fields(image: nil, show_original_name: true)

      assert_html(html, "input[name='test[original_name]']")
    end

    def test_show_notes_false_suppresses_notes_field
      html = render_fields(image: nil, show_notes: false)

      assert_no_html(html, "textarea[name='test[notes]']")
    end

    def test_notes_help_renders_help_content
      html = render_fields(image: nil, notes_help: "Custom help text")

      assert_includes(html, "Custom help text")
    end

    private

    def render_fields(image:, year_only: false, show_original_name: false,
                      show_notes: true, notes_help: nil)
      render(Components::Form::ImageFields.new(
               image: image, user: @user,
               field_for: ->(key) { field_proxy(key) },
               year_only: year_only,
               show_original_name: show_original_name,
               show_notes: show_notes,
               notes_help: notes_help
             ))
    end

    def field_proxy(key)
      Components::ApplicationForm::FieldProxy.new("test", key, nil)
    end
  end
end
