# frozen_string_literal: true

require("application_system_test_case")

class ImageUploadSystemTest < ApplicationSystemTestCase
  # Images only attach to an already-saved term (GlossaryTerms::
  # ImagesController), so this uploads from the Edit page's gallery,
  # via the glossary-term-images Stimulus controller's manual fetch --
  # not a page submission. Every copyright/license field is set away
  # from the uploader's defaults, so a value that silently fell back
  # to those defaults would fail the final assertions.
  def test_edit_glossary_term_image_upload_overrides_defaults
    setup_image_dirs

    user = users(:rolf)
    other_license = licenses(:ccnc30)
    assert_not_equal(user.license, other_license)
    term = glossary_terms(:no_images_glossary_term)
    assert_empty(term.images)

    login!(user)
    visit(edit_glossary_term_path(term))
    assert_selector("body.glossary_terms__edit")

    # Selecting a file stages it and reveals the copyright/license
    # fields -- it doesn't upload until the Upload button is pressed.
    image_path = Rails.root.join("test/images/Coprinus_comatus.jpg")
    attach_file("image_upload", image_path, visible: :all)

    assert_selector("#image_copyright_holder", wait: 5)
    set_field_value("image_copyright_holder", "Someone Else")
    select("2020", from: "image_copyright_year")
    select(other_license.display_name, from: "image_license_id")
    click_button(:glossary_term_images_upload.l)

    # The gallery starts empty (no_images_glossary_term); its
    # turbo-stream replace, once the upload lands, adds the one
    # per-image thumb-select radio. ButtonStyleRadio visually hides
    # the native input behind its styled button, hence visible: :all.
    assert_selector(
      "input[type='radio'][name='glossary_term[thumb_image_id]']",
      visible: :all, wait: 10
    )

    term.reload
    assert_equal(1, term.images.count)
    image = term.images.first
    assert_equal("Someone Else", image.copyright_holder)
    assert_equal(2020, image.when.year)
    assert_equal(other_license, image.license)
  end

  # Test that the file input rejects non-image files with an alert
  def test_file_input_rejects_non_image_files
    user = users("rolf")
    login!(user)

    # Use the projects form which has file_field_with_label
    visit(new_project_path)
    assert_selector("body.projects__new")

    # Create a temporary text file (non-image)
    text_file = Tempfile.new(["test", ".txt"])
    text_file.write("This is not an image")
    text_file.close

    begin
      # Attach the non-image file and expect an alert
      alert_text = accept_alert do
        attach_file("project_image_upload", text_file.path,
                    visible: :all)
      end

      assert_equal("Please select an image file.", alert_text)
    ensure
      text_file.unlink
    end
  end
end
