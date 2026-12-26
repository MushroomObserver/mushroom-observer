# frozen_string_literal: true

require("application_system_test_case")

class ImageUploadSystemTest < ApplicationSystemTestCase
  # Selecting a file only stages it and reveals its copyright/license/
  # date fields -- uploading and attaching both happen when Save is
  # clicked (form-images--glossary-term's job-style flow, same as
  # Observation's). Every field is set away from the uploader's
  # defaults, so a value that silently fell back to those defaults
  # would fail the final assertions.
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

    image_path = Rails.root.join("test/images/Coprinus_comatus.jpg")
    attach_file("select_images_button", image_path, visible: :all)

    # Each pending item's fields are namespaced by a client-generated
    # id, so they're found by id suffix rather than a fixed id.
    assert_selector("input[id$='_copyright_holder']", wait: 5)
    find("input[id$='_copyright_holder']").set("Someone Else")
    find("input[id$='_when_1i']").set("2020")
    find("select[id$='_license_id']").select(other_license.display_name)
    click_button(:save.ti)

    assert_selector("body.glossary_terms__show", wait: 10)
    term.reload
    assert_equal(1, term.images.count)
    image = term.images.first
    assert_equal("Someone Else", image.copyright_holder)
    assert_equal(2020, image.when.year)
    assert_equal(other_license, image.license)
  end

  # Test that the file input rejects non-image files with an alert.
  # The new-project upload field still goes through file-input's
  # validation alongside image-attachment's select action (see
  # FileField's class comment).
  def test_file_input_rejects_non_image_files
    user = users("rolf")
    login!(user)

    visit(new_project_path)
    assert_selector("body.projects__new")

    # Create a temporary text file (non-image)
    text_file = Tempfile.new(["test", ".txt"])
    text_file.write("This is not an image")
    text_file.close

    begin
      # Attach the non-image file and expect an alert
      alert_text = accept_alert do
        attach_file("project_image_upload", text_file.path, visible: :all)
      end

      assert_equal("Please select an image file.", alert_text)
    ensure
      text_file.unlink
    end
  end

  # New Project has no id yet to attach against -- the selected file
  # submits as a plain part of this create form instead
  # (new_record_upload_fields), and the controller builds and attaches
  # the Image once the project saves.
  def test_new_project_image_upload
    setup_image_dirs
    user = users(:rolf)
    license = licenses(:ccnc30)
    title = "New Record Upload Project"
    assert_nil(Project.find_by(title: title))

    login!(user)
    visit(new_project_path)
    assert_selector("body.projects__new")

    fill_in("project_title", with: title)
    image_path = Rails.root.join("test/images/Coprinus_comatus.jpg")
    attach_file("project_image_upload", image_path, visible: :all)

    assert_selector("#project_image_copyright_holder", wait: 5)
    set_field_value("project_image_copyright_holder", "Someone Else")
    select("2020", from: "project_image_copyright_year")
    select(license.display_name, from: "project_image_license_id")
    click_button(:create.ti)

    assert_selector("body.projects__show", wait: 10)
    project = Project.find_by(title: title)
    assert_not_nil(project, "Cannot find Project")
    assert_not_nil(project.image, "Project should have an attached image")
    assert_equal("Someone Else", project.image.copyright_holder)
    assert_equal(2020, project.image.when.year)
    assert_equal(license, project.image.license)
  end

  # A new GlossaryTerm has no id yet, so the selected file uploads to
  # the shared per-image endpoint and attaches after Save -- the same
  # good_image_ids flow the edit test above exercises on an existing
  # term.
  def test_new_glossary_term_image_upload
    setup_image_dirs
    user = users(:rolf)
    license = licenses(:ccnc30)
    name = "New Record Upload Term"
    assert_nil(GlossaryTerm.find_by(name: name))

    login!(user)
    visit(new_glossary_term_path)
    assert_selector("body.glossary_terms__new")

    fill_in("glossary_term_name", with: name)
    image_path = Rails.root.join("test/images/Coprinus_comatus.jpg")
    attach_file("select_images_button", image_path, visible: :all)

    assert_selector("input[id$='_copyright_holder']", wait: 5)
    find("input[id$='_copyright_holder']").set("Someone Else")
    find("input[id$='_when_1i']").set("2020")
    find("select[id$='_license_id']").select(license.display_name)
    click_button(:save.ti)

    assert_selector("body.glossary_terms__show", wait: 10)
    term = GlossaryTerm.find_by(name: name)
    assert_not_nil(term, "Cannot find GlossaryTerm")
    assert_equal(1, term.images.count)
    image = term.images.first
    assert_equal("Someone Else", image.copyright_holder)
    assert_equal(2020, image.when.year)
    assert_equal(license, image.license)
  end
end
