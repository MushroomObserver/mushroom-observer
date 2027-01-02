# frozen_string_literal: true

require "test_helper"

# Tests for the `file_field` ApplicationForm helper.
class FileFieldTest < ComponentTestCase
  include ApplicationFormFieldTestHelpers

  def setup
    @collection_number = collection_numbers(:coprinus_comatus_coll_num)
  end

  # File field tests
  def test_file_field_renders_with_defaults
    form = render_form do
      file_field(:image, label: "Upload Image")
    end

    # Wrapper with file-input controller
    assert_html(form, ".form-group[data-controller='file-input']")
    assert_includes(form, "Upload Image")

    # File input with accept attribute (default: image/*)
    assert_html(form, "input[type='file']")
    assert_html(form, "input[accept='image/*']")

    # Validation data attributes
    assert_includes(form, "file-input#validate")
    assert_includes(form, "data-file-input-target")
    assert_includes(form, "data-max-upload-size")

    # Filename display span
    assert_html(form, "span[data-file-input-target='name']")
  end

  def test_file_field_with_multiple
    form = render_form do
      file_field(:images, label: "Upload Images", multiple: true)
    end

    assert_html(form, "input[type='file'][multiple]")
    assert_html(form, "input[accept='image/*']")
  end

  # `multiple: true` skips file-input's validation (see the class
  # comment) -- form-images--observation does a per-file size check
  # instead.
  def test_file_field_with_custom_controller_multiple
    form = render_form do
      file_field(:images,
                 label: "Images",
                 multiple: true,
                 controller: "form-images--observation",
                 action: "change->form-images--observation" \
                         "#addSelectedFiles")
    end

    assert_no_html(form, "[data-controller='file-input']")
    assert_includes(form, "change->form-images--observation#addSelectedFiles")

    # Should NOT render filename display (that's for file-input controller)
    assert_not_includes(form, "data-file-input-target=\"name\"")
  end

  # A single-file custom controller gets file-input's validation
  # alongside its action.
  def test_file_field_with_custom_controller_single_file
    form = render_form do
      file_field(:upload,
                 label: "Image",
                 controller: "image-attachment",
                 action: "change->image-attachment#addSelectedFiles")
    end

    # Only file-input's scope is on this wrapper -- image-attachment's
    # scope is declared by an ancestor the caller sets up (see the
    # class comment).
    assert_html(form, "[data-controller='file-input']")
    assert_includes(form, "change->file-input#validate")
    assert_includes(form, "change->image-attachment#addSelectedFiles")
    assert_includes(form, "data-max-upload-size")

    # No filename display -- the custom controller has its preview.
    assert_not_includes(form, "data-file-input-target=\"name\"")
  end

  def test_file_field_with_custom_accept
    form = render_form do
      file_field(:document, label: "Upload PDF", accept: "application/pdf")
    end

    assert_html(form, "input[accept='application/pdf']")
  end

  def test_file_field_with_custom_button_text
    form = render_form do
      file_field(:image, label: "Image", button_text: "Choose file...")
    end

    assert_includes(form, "Choose file...")
  end
end
