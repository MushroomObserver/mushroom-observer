# frozen_string_literal: true

require "test_helper"

# Tests for the `image_namespace` ApplicationForm helper
# (app/components/application_form/upload_helpers.rb).
class UploadHelpersTest < ComponentTestCase
  include ApplicationFormFieldTestHelpers

  # Image namespace tests
  def test_image_namespace_creates_nested_fields
    observation = observations(:minimal_unknown_obs)

    form = render_upload_form(observation) do
      image_namespace(:good_image, 123) do |ns|
        render(ns.field(:notes).text(wrapper_options: { label: "Notes" }))
      end
    end

    # Should create nested param structure: observation[good_image][123][notes]
    assert_html(form, "input[name='observation[good_image][123][notes]']")
    assert_html(form, "input[id='observation_good_image_123_notes']")
  end

  def test_image_namespace_with_image_type
    observation = observations(:minimal_unknown_obs)

    form = render_upload_form(observation) do
      image_namespace(:image, 456) do |ns|
        render(ns.field(:when).text(wrapper_options: { label: "When" }))
      end
    end

    assert_html(form, "input[name='observation[image][456][when]']")
  end
end
