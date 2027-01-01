# frozen_string_literal: true

require("test_helper")

# functional tests of glossary controller and views
class GlossaryTermsControllerTest < FunctionalTestCase
  include QueryParamRoundTripTestHelpers

  ESSENTIAL_ATTRIBUTES = %w[name description].freeze

  # See QueryParamRoundTripTestHelpers.
  def test_create_query_from_url_params_recognizes_every_top_level_param
    login

    assert_all_top_level_params_survive(
      Query::GlossaryTerms, :GlossaryTerm, overrides: { by_users: rolf.id }
    )
  end

  # ---------- Test actions that Display data (index, show, etc.) --------------

  # ***** index *****
  def test_index
    # make sure public can access
    get(:index)

    assert_response(:success)
    assert_head_title(:glossary_term_index_title.l)

    GlossaryTerm.find_each do |term|
      assert_select(
        "a[href *= '#{glossary_term_path(term.id)}']", true,
        "Glossary Index missing link to #{term.unique_text_name})"
      )
    end
  end

  def test_index_by_letter
    # make sure public can access
    term = glossary_terms(:plane_glossary_term)
    get(:index, params: { letter: "P" })
    assert_select("body.glossary_terms__index")
    assert_select(
      "a[href *= '#{glossary_term_path(term.id)}']", true,
      "Glossary Index at `P` missing link to #{term.unique_text_name})"
    )
  end

  def test_index_by_id
    term = glossary_terms(:plane_glossary_term)
    get(:index, params: { id: term.id })
    assert_select("body.glossary_terms__index")
    assert_select(
      "a[href *= '#{glossary_term_path(term.id)}']", true,
      "Glossary Index at `P` missing link to #{term.unique_text_name})"
    )
  end

  # Regression: Views::Controllers::GlossaryTerms::Index::Item called
  # the removed `destroy_button` helper directly, 500ing for any admin
  # who visited the index -- no test exercised the index in admin mode.
  def test_index_admin_delete
    login
    make_admin
    get(:index)

    assert_response(:success)
    assert_select("form input[value='delete']",
                  { count: GlossaryTerm.count },
                  "Page is missing a way for admin to destroy each " \
                  "glossary term")
  end

  def q_pattern(pattern)
    { q: { model: :GlossaryTerm, pattern: } }
  end

  def test_glossary_term_search
    conic = glossary_terms(:conic_glossary_term)
    convex = glossary_terms(:convex_glossary_term)

    login
    get(:index, params: q_pattern("con"))
    assert_session_query_record_is_correct
    assert_select("body.glossary_terms__index")
    assert_select(
      "a[href*='glossary_terms/#{conic.id}']", text: conic.name
    )
    assert_select(
      "a[href*='glossary_terms/#{convex.id}']", text: convex.name
    )
  end

  # ***** show *****
  def test_show_public
    term = glossary_terms(:square_glossary_term)

    get(:show, params: { id: term.id })

    assert_response(
      :success,
      "Public should be able to view Glossary Terms without logging in"
    )
  end

  def test_show_with_multiple_images
    term = glossary_terms(:plane_glossary_term)
    assert(term.images.size > 1, "Test needs term with multiple images")

    get(:show, params: { id: term.id })

    assert_response(
      :success,
      "Glossary Terms with >1 image should be viewable without logging in"
    )
  end

  def test_show_logged_in
    term = glossary_terms(:square_glossary_term)
    assert_operator(
      term.version, :>, 1,
      "Test needs a GlossaryTerm fixture with multiple versions"
    )
    prior_version_path =
      version_of_glossary_term_path(term.id, version: term.version - 1)

    login
    get(:show, params: { id: term.id })

    assert_response(:success)
    assert_head_title(term.name)

    assert_select("#title", /#{term.name}/,
                  "Page is missing glossary term name")
    assert_select(".description", /#{term.description}/,
                  "Page is missing glossary term description")
    assert_select("a[href='#{prior_version_path}']", true,
                  "Page should have link to prior version")
    assert_select(
      "#glossary_term_authors_editors",
      { count: 1,
        text: /Creator.*: #{rolf.name}Editors: #{mary.name}, #{katrina.name}/ }
    )
    assert_select("#external_searches") do
      assert_select(
        "a[href='https://en.wikipedia.org/w/index.php?search=#{term.name}']",
        true,
        "Glossary Term missing an external search for Wikipedia"
      )
    end
  end

  def test_show_admin_delete
    term = glossary_terms(:square_glossary_term)
    login
    make_admin
    get(:show, params: { id: term.id })

    assert_select(".show_title_nav form input[value='delete']", { count: 1 },
                  "Page is missing a way for admin to destroy glossary term")
  end

  # ---------- Test actions that Display forms -- (new, edit, etc.) ------------

  # ***** new *****
  def test_new
    login
    get(:new)

    assert_response(:success)
    assert_page_title(/Create Glossary Term/)

    ESSENTIAL_ATTRIBUTES.each do |attr|
      assert_select("form [name='glossary_term[#{attr}]']", { count: 1 },
                    "Form should have one field for #{attr}")
    end
    # Select and take-photo share one `name=`, so both are
    # `input[type='file']` -- aria-label tells them apart.
    assert_select("input[type='file'][aria-label=?]",
                  :image_attachment_upload.l)
    assert_select("input[type='file'][aria-label=?]", :take_photo.l)
  end

  def test_new_no_login
    get(:new)
    assert_response(:redirect,
                    "Unlogged-in user should not be able to create term")
  end

  # ***** edit *****
  def test_edit_glossary_term
    term = glossary_terms(:conic_glossary_term)

    login
    assert(term.can_edit?(users(:rolf)))

    post(:edit, params: { id: term.id })

    assert_response(:success)
    assert_head_title("Edit Glossary Term #{term.id}: #{term.name}")

    assert_select(
      "form [name='glossary_term[name]']", { count: 1 },
      "Form should have one field for Name"
    ) do
      assert_select(
        "[value='#{term.name}']", true,
        "Name field should default to glossary term name"
      )
    end
    assert_select(
      "form [name='glossary_term[description]']",
      { text: /#{term.description}/, count: 1 },
      "Form lacks Description field that defaults to glossary term description"
    )
    assert_select("input#upload_image", false,
                  "Edit GlossaryTerm form should omit upload image field")
    assert_select(
      "#glossary_term_locked", false,
      "GlossaryTerm form should not show `Locked` input to non-admin user"
    )
  end

  def test_edit_glossary_term_no_login
    term = glossary_terms(:conic_glossary_term)

    post(:edit, params: { id: term.id })
    assert_response(:redirect,
                    "Unlogged-in user should not be able to edit term")
  end

  def test_edit_glossary_term_in_admin_mode
    term = glossary_terms(:conic_glossary_term)

    login
    make_admin
    post(:edit, params: { id: term.id })

    assert_response(:success)
    assert_select(
      "#glossary_term_locked", { count: 1 },
      "GlossaryTerm form should show `Locked` input when in admin mode"
    )
  end

  def test_edit_locked_glossary_term_by_non_admin
    term = glossary_terms(:locked_glossary_term)

    login
    post(:edit, params: { id: term.id })

    assert_flash_error
    assert_redirected_to(glossary_term_path(term))
  end

  # ---------- Test actions that Modify data: (create, update, destroy, etc.) --

  # ***** create *****
  def test_create_glossary_term
    user = login
    params = create_term_params

    assert_no_difference("Image.count") do
      post(:create, params: params)
    end

    term = GlossaryTerm.find_by(name: params[:glossary_term][:name])
    assert_not_nil(term, "Cannot find GlossaryTerm")
    assert_equal(params[:glossary_term][:name], term.name)
    assert_equal(params[:glossary_term][:description], term.description)
    assert_not_nil(term.rss_log)
    assert_equal(user.id, term.user_id)
    assert_response(:redirect)
  end

  # Mirrors Observation's create flow: a file uploads to the shared
  # per-image endpoint first (Images::UploadsController#create, no
  # target_type -- see base_controller.js#uploadItem), and its id
  # rides along as good_image_ids. Attachment happens after the term
  # saves (GlossaryTermsController#attach_good_images).
  def test_create_glossary_term_attaches_uploaded_image
    image = images(:disconnected_coprinus_comatus_image)
    login
    params = create_term_params
    params[:glossary_term][:good_image_ids] = image.id.to_s

    post(:create, params: params)

    term = GlossaryTerm.find_by(name: params[:glossary_term][:name])
    assert_not_nil(term, "Cannot find GlossaryTerm")
    assert(term.images.member?(image))
    assert_equal(image, term.thumb_image)
  end

  # An id in both good_image_ids and reused_image_ids (staged via the
  # Reuse modal) logs as reused; an id only in good_image_ids (a
  # fresh upload) logs as created.
  def test_create_glossary_term_logs_reused_image_separately_from_created
    reused_image = images(:disconnected_coprinus_comatus_image)
    created_image = images(:in_situ_image)
    login
    params = create_term_params
    params[:glossary_term][:good_image_ids] =
      "#{reused_image.id} #{created_image.id}"
    params[:glossary_term][:reused_image_ids] = reused_image.id.to_s

    post(:create, params: params)

    term = GlossaryTerm.find_by(name: params[:glossary_term][:name])
    assert_not_nil(term, "Cannot find GlossaryTerm")
    notes = term.rss_log.notes
    assert_match(/log_image_reused/, notes)
    assert_match(/log_image_created/, notes)
  end

  # must_have_description_or_image checks `thumb_image` at save time
  # -- the uploaded image's id has to set `thumb_image` in memory
  # before `save`, not only after it's joined, or a description-less
  # term with only an image fails validation.
  def test_create_glossary_term_with_only_uploaded_image_no_description
    image = images(:disconnected_coprinus_comatus_image)
    login
    params = create_term_params
    params[:glossary_term][:description] = ""
    params[:glossary_term][:good_image_ids] = image.id.to_s

    assert_difference("GlossaryTerm.count", 1) do
      post(:create, params: params)
    end

    term = GlossaryTerm.find_by(name: params[:glossary_term][:name])
    assert_not_nil(term, "Cannot find GlossaryTerm")
    assert(term.images.member?(image))
    assert_equal(image, term.thumb_image)
  end

  # A file uploads to the shared per-image endpoint in a separate
  # request, just like the carousel's JS does -- the create POST only
  # carries the resulting image's id, not the file itself. Builds that
  # image the same way Images::UploadsController#create does, rather
  # than a cross-controller HTTP round trip this functional test can't
  # make.
  def test_create_glossary_term_with_uploaded_file
    setup_image_dirs
    user = login
    file = Rack::Test::UploadedFile.new(
      Rails.root.join("test/images/Coprinus_comatus.jpg").to_s, "image/jpeg"
    )
    result = File.stub(:rename, false) do
      Image::Upload.create(
        { file: file, user: user, when: Date.new(2020, 1, 1),
          copyright_holder: "Someone Else", license: user.license }
      )
    end
    image = result.image

    params = create_term_params.deep_dup
    params[:glossary_term][:description] = ""
    params[:glossary_term][:good_image_ids] = image.id.to_s
    post(:create, params: params)

    term = GlossaryTerm.find_by(name: params[:glossary_term][:name])
    assert_not_nil(term, "Cannot find GlossaryTerm")
    assert_equal(1, term.images.count)
    assert_equal(image, term.thumb_image)
    assert_equal("Someone Else", image.copyright_holder)
    assert_equal(2020, image.when.year)
    assert_equal(user.license, image.license)
  end

  def test_create_glossary_term_no_name
    params = create_term_params
    params[:glossary_term][:name] = ""
    login

    assert_no_difference("GlossaryTerm.count") do
      post(:create, params: params)
    end
    assert_flash(:glossary_error_name_blank)
    assert_unprocessable
    assert_select("form[data-turbo='true']")
  end

  def test_create_glossary_term_no_description_or_image
    params = create_term_params
    params[:glossary_term][:description] = ""
    login

    assert_no_difference("GlossaryTerm.count") do
      post(:create, params: params)
    end
    assert_flash(:glossary_error_description_or_image)
  end

  def test_create_glossary_term_duplicate_name
    existing_name = GlossaryTerm.reorder(created_at: :asc).first.name
    params = create_term_params
    params[:glossary_term][:name] = existing_name
    login

    assert_no_difference("GlossaryTerm.count") do
      post(:create, params: params)
    end
    assert_flash(:glossary_error_duplicate_name)
  end

  # ***** update *****
  def test_update_glossary_term
    term = glossary_terms(:conic_glossary_term)
    creator = term.user
    user = mary
    assert_not_equal(user, creator,
                     "Test needs user who didn't create the term.")
    params = changes_to_conic

    login(user.login)
    assert_difference("term.versions.count") do
      post(:update, params: params)
    end
    assert_equal(params[:glossary_term][:name], term.reload.name)
    assert_equal(params[:glossary_term][:description], term.description)
    assert_equal(creator, term.user,
                 "Editing a Term should not change term.user")
    assert_redirected_to(glossary_term_path(term.id))
  end

  def test_update_glossary_term_lock_by_admin
    term = glossary_terms(:conic_glossary_term)
    assert_not(term.locked?, "Test needs an unlocked GlossaryTerm fixture")

    login
    make_admin
    post(:update,
         params: { id: term.id,
                   glossary_term: {
                     locked: true,
                     good_image_ids: term.images.map(&:id).join(" ")
                   } })

    assert_equal(true, term.reload.locked)
  end

  def test_update_glossary_term_lock_by_non_admin
    term = glossary_terms(:conic_glossary_term)
    assert_not(term.locked?, "Test needs an unlocked GlossaryTerm fixture")

    login
    post(:update,
         params: { id: term.id,
                   glossary_term: {
                     locked: true,
                     good_image_ids: term.images.map(&:id).join(" ")
                   } })

    assert_equal(false, term.reload.locked)
  end

  def test_update_glossary_term_unlock_by_admin
    term = glossary_terms(:locked_glossary_term)

    login
    make_admin
    post(:update,
         params: { id: term.id,
                   glossary_term: {
                     locked: false,
                     good_image_ids: term.images.map(&:id).join(" ")
                   } })

    assert_equal(false, term.reload.locked)
  end

  def test_update_glossary_term_thumb_image_id
    term = glossary_terms(:plane_glossary_term)
    other_image = images(:plane_image_example)
    assert_not_equal(other_image.id, term.thumb_image_id)

    login
    post(:update,
         params: { id: term.id,
                   glossary_term: {
                     name: term.name,
                     description: term.description,
                     good_image_ids: term.images.map(&:id).join(" "),
                     thumb_image_id: other_image.id
                   } })

    assert_equal(other_image.id, term.reload.thumb_image_id)
  end

  def test_update_glossary_term_thumb_image_id_rejects_foreign_image
    term = glossary_terms(:plane_glossary_term)
    foreign_image = images(:in_situ_image)
    assert_not(term.images.member?(foreign_image))
    original_thumb_id = term.thumb_image_id

    login
    post(:update,
         params: { id: term.id,
                   glossary_term: {
                     name: term.name,
                     description: term.description,
                     good_image_ids: term.images.map(&:id).join(" "),
                     thumb_image_id: foreign_image.id
                   } })

    assert_equal(original_thumb_id, term.reload.thumb_image_id)
  end

  # A thumb_image_id choice naming a pending (not yet attached)
  # good_image is accepted -- the term has no id-checkable association
  # to it yet, only the good_image_ids list to check against.
  def test_update_glossary_term_thumb_image_id_accepts_pending_image
    term = glossary_terms(:plane_glossary_term)
    login
    image = images(:disconnected_coprinus_comatus_image)

    post(:update,
         params: { id: term.id,
                   glossary_term: {
                     name: term.name,
                     description: term.description,
                     good_image_ids:
                       "#{term.images.map(&:id).join(" ")} #{image.id}",
                     thumb_image_id: image.id.to_s
                   } })

    term.reload
    assert(term.images.member?(image))
    assert_equal(image.id, term.thumb_image_id)
  end

  def test_update_glossary_term_no_name
    params = changes_to_conic.merge
    params[:glossary_term][:name] = ""
    # This posts to :create, building a brand new term -- conic's
    # images have nothing to do with it.
    params[:glossary_term].delete(:good_image_ids)
    login

    post(:create, params: params)
    assert_flash(:glossary_error_name_blank)
  end

  def test_update_glossary_term_no_description_or_image
    params = changes_to_conic.merge
    params[:glossary_term][:description] = ""
    # This posts to :create, building a brand new term -- conic's
    # images have nothing to do with it.
    params[:glossary_term].delete(:good_image_ids)
    login

    post(:create, params: params)
    assert_flash(:glossary_error_description_or_image)
  end

  def test_update_glossary_term_duplicate_name
    existing_name = GlossaryTerm.where.not(name: "Conic").first.name
    params = changes_to_conic.merge
    params[:glossary_term][:name] = existing_name
    login

    post(:update, params: params)
    assert_flash(:glossary_error_duplicate_name)
  end

  # A removed image must not be detached when the rest of the
  # submission fails validation -- the duplicate-name failure here
  # must leave conic_glossary_term's only image in place.
  def test_update_glossary_term_duplicate_name_does_not_detach_image
    term = glossary_terms(:conic_glossary_term)
    image = images(:conic_image)
    assert(term.images.member?(image))
    existing_name = GlossaryTerm.where.not(name: "Conic").first.name
    params = changes_to_conic.merge
    params[:glossary_term][:name] = existing_name
    params[:glossary_term][:good_image_ids] = ""
    login

    post(:update, params: params)

    assert_flash(:glossary_error_duplicate_name)
    assert(term.reload.images.member?(image))
  end

  def test_update_glossary_term_edits_good_image_metadata
    term = glossary_terms(:conic_glossary_term)
    image = images(:conic_image)
    params = changes_to_conic.merge
    params[:glossary_term][:good_image] =
      { image.id.to_s => { notes: "Edited notes" } }
    login

    post(:update, params: params)

    assert_redirected_to(glossary_term_path(term.id))
    assert_equal("Edited notes", image.reload.notes)
  end

  # An edited good_image's fields must not persist when the rest of
  # the submission fails validation -- the duplicate-name failure
  # here must leave conic_image's notes unchanged.
  def test_update_glossary_term_duplicate_name_does_not_persist_good_image_edit
    image = images(:conic_image)
    original_notes = image.notes
    existing_name = GlossaryTerm.where.not(name: "Conic").first.name
    params = changes_to_conic.merge
    params[:glossary_term][:name] = existing_name
    params[:glossary_term][:good_image] =
      { image.id.to_s => { notes: "Edited notes" } }
    login

    post(:update, params: params)

    assert_flash(:glossary_error_duplicate_name)
    assert_equal(original_notes, image.reload.notes)
  end

  # ***** destroy *****
  def test_destroy_glossary_term_lacking_images
    term = glossary_terms(:no_images_glossary_term)

    login
    make_admin
    delete(:destroy, params: { id: term.id })

    assert_flash_success
    assert_response(:redirect)
    assert_not(GlossaryTerm.exists?(term.id), "Failed to destroy GlossaryTerm")
  end

  def test_destroy_glossary_term_has_images
    term = glossary_terms(:unused_thumb_and_used_image_glossary_term)
    unused_image = term.thumb_image
    used_image = term.other_images.first
    assert_equal(1, unused_image.all_subjects.count,
                 "unused_image should only be used by one subject")
    assert_operator(1, "<", used_image.all_subjects.count,
                    "used_image should be used by more than one subject")

    login
    make_admin
    delete(:destroy, params: { id: term.id })

    assert_flash_success
    assert_response(:redirect)
    assert_not(GlossaryTerm.exists?(term.id), "Failed to destroy GlossaryTerm")

    assert_not(Image.exists?(unused_image.id),
               "Failed to destroy unused Image #{unused_image.id}")
    assert(Image.exists?(used_image.id),
           "Image #{used_image.id} which was used elsewhere was destroyed")
  end

  def test_destroy_glossary_term_no_login
    term = GlossaryTerm.reorder(created_at: :asc).first
    login(users(:zero_user).login)
    delete(:destroy, params: { id: term.id })

    assert_flash(:permission_denied)
    assert_response(:redirect)
    assert(GlossaryTerm.exists?(term.id),
           "Non-admin should not be able to destroy glossary term")
  end

  def test_destroy_glossary_term_fails
    term = glossary_terms(:no_images_glossary_term)

    login
    make_admin
    # `find_or_goto_index` uses `GlossaryTerm.show_includes.find_by`,
    # and the destroy refetches via `GlossaryTerm.find` — stub both
    # paths so the controller sees our destroy-mocked instance.
    term.stub(:destroy, false) do
      GlossaryTerm.stub(:show_includes, GlossaryTerm) do
        GlossaryTerm.stub(:find_by, term) do
          GlossaryTerm.stub(:find, term) do
            delete(:destroy, params: { id: term.id })
          end
        end
      end
    end

    assert_redirected_to(glossary_term_path(term.id),
                         "It should redisplay a Term it fails to destroy")
  end
  # ---------- helpers ---------------------------------------------------------

  def create_term_params
    {
      glossary_term: {
        name: "Xevnoc",
        description: "Convex spelled backward"
      }
    }.freeze
  end

  # good_image_ids must carry the term's current images. Omitting
  # it detaches every attached image. detach_removed_images treats
  # a missing id as "no longer wanted."
  def changes_to_conic
    term = glossary_terms(:conic_glossary_term)
    {
      id: term.id,
      glossary_term: {
        name: "Xevnoc",
        description: "Convex spelled backward",
        good_image_ids: term.images.map(&:id).join(" ")
      }
    }.freeze
  end
end
