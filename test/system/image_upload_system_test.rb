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
        attach_file("project_image_select_images_button", text_file.path,
                    visible: :all)
      end

      assert_equal("Please select an image file.", alert_text)
    ensure
      text_file.unlink
    end
  end

  # New Project has no id yet to attach against -- the selected file
  # submits as a plain part of this create form instead, and the
  # controller builds and attaches the Image once the project saves.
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
    attach_file("project_image_select_images_button", image_path,
                visible: :all)

    assert_selector("#project_image_copyright_holder", wait: 5)
    set_field_value("project_image_copyright_holder", "Someone Else")
    set_field_value("project_image_when_1i", "2020")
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

  # Regression: a dropped file used to stage only a client-side
  # preview, not touching the select/take-photo inputs the form
  # submits -- Save silently saved the Project with no image.
  # image-attachment#stageDroppedFile copies the dropped file onto
  # the select input before staging it.
  def test_new_project_image_drag_drop_upload
    setup_image_dirs
    user = users(:rolf)
    title = "New Record Drag Drop Project"
    assert_nil(Project.find_by(title: title))

    login!(user)
    visit(new_project_path)
    assert_selector("body.projects__new")

    fill_in("project_title", with: title)
    image_path = Rails.root.join("test/images/Coprinus_comatus.jpg")
    drop_file_on_form(image_path)

    assert_selector("#project_image_copyright_holder", wait: 5)
    click_button(:create.ti)

    assert_selector("body.projects__show", wait: 10)
    project = Project.find_by(title: title)
    assert_not_nil(project, "Cannot find Project")
    assert_not_nil(project.image, "Project should have an attached image")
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

  # Clicking Remove on a persisted project's current image clears the
  # slot client-side (preview hidden, image_id blanked) with no
  # request -- only Save writes the detach to the db.
  def test_project_admin_image_manager_remove
    project = projects(:eol_project)
    assert_not_nil(project.image)

    login!(project.user)
    visit(project_admin_path(project_id: project.id))

    find("[data-action='image-attachment#remove']").click

    assert_selector("img[data-image-attachment-target='previewImg'].d-none",
                    visible: :hidden)
    assert_field("project[image_id]", with: "", type: :hidden)

    click_button(:save_edits.ti)

    assert_current_path(project_path(project.id))
    assert_nil(project.reload.image)
  end

  # Selecting a file for a persisted project with no current image
  # previews it in the same slot a current image would occupy, client-
  # side, before Save attaches it.
  def test_project_admin_image_manager_upload
    setup_image_dirs
    project = projects(:empty_project)
    assert_nil(project.image)
    license = licenses(:ccnc30)

    login!(project.user)
    visit(project_admin_path(project_id: project.id))

    assert_selector("img[data-image-attachment-target='previewImg'].d-none",
                    visible: :hidden)

    image_path = Rails.root.join("test/images/Coprinus_comatus.jpg")
    attach_file("project_image_select_images_button", image_path,
                visible: :all)

    assert_no_selector(
      "img[data-image-attachment-target='previewImg'].d-none",
      visible: :all, wait: 5
    )
    set_field_value("project_image_copyright_holder", "Someone Else")
    set_field_value("project_image_when_1i", "2020")
    select(license.display_name, from: "project_image_license_id")
    click_button(:save_edits.ti)

    assert_current_path(project_path(project.id))
    image = project.reload.image
    assert_not_nil(image, "Project should have an attached image")
    assert_equal("Someone Else", image.copyright_holder)
    assert_equal(2020, image.when.year)
    assert_equal(license, image.license)
  end

  # Same slot behavior as Project's, on the profile edit page --
  # Remove clears client-side, Save writes the detach.
  def test_profile_image_manager_remove
    user = users(:rolf)
    assert_not_nil(user.image)

    login!(user)
    visit(edit_account_profile_path)

    find("[data-action='image-attachment#remove']").click

    assert_selector("img[data-image-attachment-target='previewImg'].d-none",
                    visible: :hidden)
    assert_field("user[image_id]", with: "", type: :hidden)

    click_button(:update.ti)

    assert_current_path(user_path(user.id))
    assert_nil(user.reload.image)
  end

  # Same slot behavior as Project's -- the file submits with the
  # page's Form, in a column alongside the name/location fields, one
  # Save.
  def test_profile_image_manager_upload
    setup_image_dirs
    user = users(:mary)
    assert_nil(user.image)
    license = licenses(:ccnc30)

    login!(user)
    visit(edit_account_profile_path)

    assert_selector("img[data-image-attachment-target='previewImg'].d-none",
                    visible: :hidden)

    image_path = Rails.root.join("test/images/Coprinus_comatus.jpg")
    attach_file("user_image_select_images_button", image_path,
                visible: :all)

    assert_no_selector(
      "img[data-image-attachment-target='previewImg'].d-none",
      visible: :all, wait: 5
    )
    set_field_value("user_image_copyright_holder", "Someone Else")
    set_field_value("user_image_when_1i", "2020")
    select(license.display_name, from: "user_image_license_id")
    click_button(:update.ti)

    assert_current_path(user_path(user.id))
    image = user.reload.image
    assert_not_nil(image, "User should have an attached image")
    assert_equal("Someone Else", image.copyright_holder)
    assert_equal(2020, image.when.year)
    assert_equal(license, image.license)
  end

  # Picking a reuse image only stages its id in the form -- nothing
  # attaches until Save. The Reset link drops the staged pick and
  # shows the user's current image again, without saving anything.
  def test_profile_reuse_pick_discarded_via_reset_link
    user = users(:rolf)
    original_image = user.image
    assert_not_nil(original_image)
    other_image = images(:commercial_inquiry_image)
    assert_not_equal(original_image, other_image)

    login!(user)
    visit(edit_account_profile_path)
    assert_field("user[image_id]", with: original_image.id.to_s,
                                   type: :hidden)
    assert_no_link(:image_reset_pick.l)

    # Reuse is hidden alongside an image already showing -- Remove
    # reveals it first (test_profile_remove_reveals_add_controls
    # covers that reveal by itself).
    find("[data-action='image-attachment#remove']").click
    click_link(:image_attachment_reuse.l)
    assert_selector("#reuse_panel")
    within("#box_#{other_image.id}") { click_button(:use.ti) }

    assert_field("user[image_id]", with: other_image.id.to_s, type: :hidden)
    assert_equal(original_image, user.reload.image)

    # A plain reload of this exact landing page keeps showing the
    # staged pick -- image_id is part of the URL, same as any other
    # query param surviving a refresh.
    visit(page.current_url)
    assert_field("user[image_id]", with: other_image.id.to_s, type: :hidden)

    click_link(:image_reset_pick.l)

    assert_field("user[image_id]", with: original_image.id.to_s,
                                   type: :hidden)
    assert_equal(original_image, user.reload.image)
  end

  # Submitting the pattern field filters the picker's grid in place,
  # via a turbo-stream pane refresh -- no navigation, no page reload.
  def test_profile_reuse_pattern_filter_replaces_grid
    user = users(:rolf)
    match = images(:connected_coprinus_comatus_image)
    other = images(:agaricus_campestris_image)
    assert_equal(user, match.user)
    assert_equal(user, other.user)

    login!(user)
    visit(edit_account_profile_path)
    find("[data-action='image-attachment#remove']").click
    click_link(:image_attachment_reuse.l)
    assert_selector("#reuse_panel")
    assert_selector("#box_#{match.id}")
    assert_selector("#box_#{other.id}")

    within("#reuse_panel") do
      fill_in("pattern", with: "Coprinus")
      click_button(:image_reuse_search.l)
    end

    assert_selector("#reuse_panel", wait: 5)
    assert_selector("#box_#{match.id}")
    assert_no_selector("#box_#{other.id}")
  end

  # Reuse/select/paste-drag stay hidden while there's already an
  # image showing -- Remove is the only offer until the slot is
  # empty.
  def test_profile_remove_reveals_add_controls
    user = users(:rolf)
    assert_not_nil(user.image)

    login!(user)
    visit(edit_account_profile_path)

    assert_selector("[data-image-attachment-target='addControls'].d-none",
                    visible: :hidden)

    find("[data-action='image-attachment#remove']").click

    assert_no_selector(
      "[data-image-attachment-target='addControls'].d-none",
      visible: :all
    )
    assert_selector(".drop-paste-hint")
  end

  # An empty slot must not reserve the form's 200px crop box -- only
  # the "No image yet" message and the add-image controls should
  # show, right at the top of the section. Picking a file reveals the
  # image at that crop size and hides the message.
  def test_project_admin_empty_slot_has_no_reserved_height
    setup_image_dirs
    project = projects(:empty_project)
    assert_nil(project.image)

    login!(project.user)
    visit(project_admin_path(project_id: project.id))

    assert_selector("[data-image-attachment-target='emptyMessage']",
                    text: :project_current_image_none.l)
    empty_height = evaluate_script(
      "document.querySelector('.banner-image-wrap').offsetHeight"
    )
    assert_operator(empty_height, :<, 50,
                    "empty slot reserved #{empty_height}px")

    image_path = Rails.root.join("test/images/Coprinus_comatus.jpg")
    attach_file("project_image_select_images_button", image_path,
                visible: :all)

    assert_selector(
      "[data-image-attachment-target='emptyMessage'].d-none",
      visible: :hidden, wait: 5
    )
    filled_height = evaluate_script(
      "document.querySelector('.banner-image-wrap').offsetHeight"
    )
    assert_equal(200, filled_height)
  end

  # Observation/GlossaryTerm's Reuse pane is multi-select: each
  # checkbox toggles immediately -- checking stages the image into
  # the carousel/good_image_ids, unchecking removes it again. Nothing
  # attaches until Save.
  def test_glossary_term_reuse_checkbox_toggles_carousel_immediately
    term = glossary_terms(:no_images_glossary_term)
    assert_empty(term.images)
    image = images(:commercial_inquiry_image)

    login!(users(:rolf))
    visit(edit_glossary_term_path(term))
    assert_selector("body.glossary_terms__edit")

    click_link(:image_attachment_reuse.l)
    assert_selector("#reuse_panel")

    within("#box_#{image.id}") { check("image_ids_#{image.id}") }
    assert_selector("#carousel_item_#{image.id}", visible: :all, wait: 5)
    assert_field("glossary_term[good_image_ids]", with: image.id.to_s,
                                                  type: :hidden)

    within("#box_#{image.id}") { uncheck("image_ids_#{image.id}") }
    assert_no_selector("#carousel_item_#{image.id}", visible: :all, wait: 5)
    assert_field("glossary_term[good_image_ids]", with: "", type: :hidden)

    assert_empty(term.reload.images)
  end

  # Picking a second reuse checkbox must not leave the carousel with
  # two simultaneously-"active" slides (they stack via the carousel's
  # negative-margin CSS, so both would show through each other) or
  # leave the thumbnails nav hidden -- base_controller.js's
  # itemTargetConnected/thumbnailTargetConnected used to skip
  # sortCarousel() entirely for reuse-picked ("good") items.
  def test_glossary_term_reuse_checkbox_multiselect_carousel_state
    term = glossary_terms(:no_images_glossary_term)
    assert_empty(term.images)
    image1 = images(:commercial_inquiry_image)
    image2 = images(:disconnected_coprinus_comatus_image)

    login!(users(:rolf))
    visit(edit_glossary_term_path(term))
    assert_selector("body.glossary_terms__edit")

    click_link(:image_attachment_reuse.l)
    assert_selector("#reuse_panel")

    within("#box_#{image1.id}") { check("image_ids_#{image1.id}") }
    assert_selector("#carousel_item_#{image1.id}", visible: :all, wait: 5)
    within("#box_#{image2.id}") { check("image_ids_#{image2.id}") }
    assert_selector("#carousel_item_#{image2.id}", visible: :all, wait: 5)

    assert_field("glossary_term[good_image_ids]",
                 with: "#{image1.id} #{image2.id}", type: :hidden)
    # Class state, not rendering, is what's checked here -- the pane
    # overlay hides #content (and the carousel inside it) while it's
    # open, so a `visible: true` check would see nothing either way.
    assert_selector(".carousel-item.active", count: 1, visible: :all)
    assert_no_selector("#added_thumbnails.d-none", visible: :all)

    # A checkbox's checked state doesn't persist across a pane
    # close/reopen (each open is a fresh server render), so unchecking
    # has to happen in the pane session check() ran in.
    within("#box_#{image1.id}") { uncheck("image_ids_#{image1.id}") }
    assert_no_selector("#carousel_item_#{image1.id}", visible: :all, wait: 5)
    assert_field("glossary_term[good_image_ids]", with: image2.id.to_s,
                                                  type: :hidden)
    assert_selector(".carousel-item.active", count: 1, visible: :all)
    assert_selector("#added_thumbnails.d-none", visible: :all)

    # Closing the pane confirms the carousel renders correctly once
    # it's back on screen, not just that the classes were right while
    # hidden behind the pane.
    find_by_id("content_pane_close").click
    assert_selector(".carousel-item.active", count: 1)
    assert_no_selector("#carousel_item_#{image1.id}")
    assert_selector("#carousel_item_#{image2.id}.active")

    assert_empty(term.reload.images)
  end

  private

  # Cuprite has no native drop-a-file gesture, so this builds one:
  # attach the file to a throwaway hidden input to get a File object
  # with bytes, wrap it in a DataTransfer, and dispatch a drop event
  # on the form carrying that DataTransfer -- the shape
  # drag_drop_paste.js's drop listener reads.
  def drop_file_on_form(path)
    execute_script(<<~JS)
      const probe = document.createElement("input");
      probe.type = "file";
      probe.id = "drop_probe";
      document.body.appendChild(probe);
    JS
    attach_file("drop_probe", path, visible: :all)
    execute_script(<<~JS)
      const probe = document.getElementById("drop_probe");
      const dataTransfer = new DataTransfer();
      dataTransfer.items.add(probe.files[0]);
      probe.remove();
      const event = new DragEvent("drop", {
        bubbles: true, cancelable: true, dataTransfer: dataTransfer
      });
      document.querySelector("form[data-controller~='image-attachment']")
        .dispatchEvent(event);
    JS
  end
end
