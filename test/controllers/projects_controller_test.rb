# frozen_string_literal: true

require("test_helper")

class ProjectsControllerTest < FunctionalTestCase
  include QueryParamRoundTripTestHelpers

  # See QueryParamRoundTripTestHelpers.
  def test_create_query_from_url_params_recognizes_every_top_level_param
    login

    assert_all_top_level_params_survive(
      Query::Projects, :Project,
      overrides: {
        id_in_set: projects(:bolete_project).id,
        by_users: rolf.id,
        members: rolf.id
      }
    )
  end

  def build_params(title, summary, start_date: nil, end_date: nil, **opts)
    {
      project: {
        title: title,
        summary: summary,
        field_slip_prefix: "",
        place_name: opts.fetch(:place_name, ""),
        open_membership: false,
        "start_date(1i)" => start_date&.year,
        "start_date(2i)" => start_date&.month,
        "start_date(3i)" => start_date&.day,
        "end_date(1i)" => end_date&.year,
        "end_date(2i)" => end_date&.month,
        "end_date(3i)" => end_date&.day,
        dates_any: opts.fetch(:dates_any, "false")
      }
    }
  end

  ##### Helpers (which also assert) ############################################
  def add_project_helper(title, summary)
    post_requires_login(:create, build_params(title, summary))
    assert_form_action(action: :create)
    assert_unprocessable
    assert_select("form[data-turbo='true']")
  end

  def edit_project_helper(title, project)
    params = build_params(title, project.summary)
    params[:id] = project.id
    put_requires_user(:update, { action: :show }, params)
    assert_form_action(action: :update, id: project.id)
    assert_unprocessable
    assert_select("form[data-turbo='true']")
  end

  def destroy_project_helper(project, changer)
    assert(project)
    drafts = NameDescription.where(source_name: project.title)
    assert_not(drafts.empty?)
    params = { id: project.id.to_s }

    requires_user(:destroy, { action: :show }, params, changer.login)

    assert_redirected_to(project_path(project.id))
    assert(Project.find(project.id))
    assert(UserGroup.find(project.user_group.id))
    assert(UserGroup.find(project.admin_group.id))
    assert_obj_arrays_equal(drafts,
                            NameDescription.where(source_name: project.title))
  end

  ##############################################################################

  def test_show_project
    login("zero") # Not the owner of eol_project
    p_id = projects(:eol_project).id
    get(:show, params: { id: p_id })

    assert_response(:success)
    assert_select(
      "a[href*=?]", new_project_admin_request_path(project_id: p_id)
    )
    assert_no_edit_button(projects(:eol_project))
    assert_select(
      "a[href*=?]", new_project_member_path(project_id: p_id), count: 0
    )
    assert_select("form[action=?]", list_add_dispatch_path, count: 1)
    assert_select("h1#title", /\S/,
                  "H1 title element should exist and contain content")
    assert_select("div#project_banner", true,
                  "Project banner div should be present")
  end

  def test_show_project_with_join_button
    project = projects(:open_membership_project)
    login("rolf") # not a member of open_membership_project
    assert(project.open_membership)
    assert_not(project.member?(rolf))

    get(:show, params: { id: project.id })

    assert_response(:success)
    msg = "Join button should be present for non-member on open project"
    assert_select_text_includes("form button", :show_project_join.l,
                                count: 1, msg: msg)
  end

  def test_show_project_without_banner
    login("zero") # Not the owner of eol_project
    p_id = projects(:empty_project).id
    get(:show, params: { id: p_id })
    assert_select("h1#title", /\S/,
                  "H1 title element should exist and contain content")
    assert_select("div#project_banner", true,
                  "Project banner div should exist")
    assert_select("div.banner-image-wrap", false,
                  "Banner image should be absent for projects without images")
  end

  def test_show_project_nonexistent
    p_id = -1

    login("zero")
    get(:show, params: { id: p_id })

    assert_redirected_to(projects_path)
  end

  def test_show_project_logged_in_owner
    project = projects(:eol_project)

    login(project.user.login)
    get(:show, params: { id: project.id })

    assert_response(:success)
    assert_select(
      "a[href=?]", project_admin_path(project_id: project.id),
      true,
      "Project owner should see Admin tab linking to admin page"
    )
  end

  def test_show_project_logged_in_admin
    project = projects(:eol_project)
    assert(project.admin?(mary))

    login(mary.login)
    get(:show, params: { id: project.id })

    assert_response(:success)
    assert_select(
      "a[href=?]", project_admin_path(project_id: project.id),
      true,
      "Project admin should see Admin tab linking to admin page"
    )
    assert_select(
      "form[action=?]", project_administration_path(project_id: project.id),
      false,
      "Existing project admins should not see the Administer Project button"
    )
  end

  def test_show_project_administer_button_for_site_admin
    project = projects(:eol_project)
    site_admin = users(:admin)
    assert_not(project.is_admin?(site_admin),
               "Test setup: site admin should not yet be a project admin")

    login(site_admin.login)
    get(:show, params: { id: project.id })

    assert_response(:success)
    assert_select(
      "form[action=?]", project_administration_path(project_id: project.id),
      true,
      "Site Admin not in admin_group should see the Administer Project button"
    )
  end

  def test_show_project_no_administer_button_for_non_site_admin
    project = projects(:eol_project)
    login(katrina.login)
    get(:show, params: { id: project.id })

    assert_response(:success)
    assert_select(
      "form[action=?]", project_administration_path(project_id: project.id),
      false,
      "Non-site-admin should not see the Administer Project button"
    )
  end

  def test_show_project_with_location
    project = projects(:albion_project)
    login
    get(:show, params: { id: project.id })

    assert_select("a[href*=?]", location_path(project.location.id))
  end

  def test_show_project_with_empty_list
    project = projects(:empty_list_project)
    login
    get(:show, params: { id: project.id })

    assert(project.species_lists.any?)
    assert_select("a[href*=?]", species_lists_path(project:), { minimum: 1 },
                  "Page is missing a link to observation list")

    assert_not(project.observations.any?)
    assert_select("a[href*=?]", observations_path(project:), { count: 0 },
                  "The project should not have any observations")
  end

  # exposes bug found ruing development
  def test_show_project_with_location_stradding_date_line
    project = projects(:wrangel_island_project)
    login

    get(:show, params: { id: project.id })

    assert_response(:success)
  end

  def test_show_project_with_date_range
    project = projects(:pinned_date_range_project)
    login
    get(:show, params: { id: project.id })
    assert_response(:success)
    expected_range = "#{project.start_date.strftime("%Y-%m-%d")} to " \
                      "#{project.end_date.strftime("%Y-%m-%d")}"
    # NOTE: this project has no banner_image
    assert_select("#project_banner", { text: /#{expected_range}/ },
                  "Date range missing from Project banner")
  end

  def test_show_project_with_constraint_violations
    project = projects(:falmouth_2023_09_project)
    violations_count = project.count_violations
    assert(violations_count.positive?,
           "Test needs Project fixture with constraint violations")
    user = project.user

    login(user.login)
    get(:show, params: { id: project.id })

    assert_select("a[href*=?]", project_violations_path(project.id),
                  { minimum: 1 }, "Page is missing a link to violations")
  end

  def test_index
    login
    get(:index)

    assert_page_title(:projects.ti)
    assert_select("body.projects__index .list-group")
  end

  def test_index_member
    login

    get(:index, params: { member: dick.id })

    assert_select("body.projects__index .list-group")
    assert_page_title(:projects.ti)
  end

  def test_index_member_single_match_redirects
    project = projects(:lone_wolf_project)
    assert(Project.members(lone_wolf.id).one?)

    login
    get(:index, params: { member: lone_wolf.id })

    assert_redirected_to(project_path(project.id))
  end

  def test_index_member_bad_id_redirects_to_projects_index
    login
    bogus_id = User.maximum(:id).to_i + 1000

    get(:index, params: { member: bogus_id })

    assert_flash_error
    assert_redirected_to(projects_path)
  end

  def test_index_pattern_search_multiple_hits
    pattern = "Project"

    login
    get(:index, params: { q: { model: :Project, pattern: } })

    assert_page_title(:projects.ti)
    assert_displayed_filters("#{:query_pattern.l}: #{pattern}")
  end

  def test_add_project
    requires_login(:new)

    assert_form_action(action: :create)
    assert_select(
      'select[id ^= "project_start_date"]', { count: 2 },
      "Form should have selects for starting month and day"
    )
    assert_select(
      'input[id ^= "project_start_date"]', { count: 1 },
      "Form should have text input for starting year"
    )
    assert_select(
      'select[id ^= "project_end_date"]', { count: 2 },
      "Form should have selects for ending month and day"
    )
    assert_select(
      'input[id ^= "project_end_date"]', { count: 1 },
      "Form should have text input for ending year"
    )

    assert_select(
      "input[type=radio][id=project_dates_any_true]", { count: 1 },
      "Missing radio button to make project dates any dates"
    )
    assert_select(
      "input[type=radio][id=project_dates_any_false]", { count: 1 },
      "Missing radio button to make project dates a range"
    )

    assert_select(
      "input[type=radio][id=project_dates_any_true][checked]",
      { count: 1 },
      "'Any' dates radio button should be checked by default"
    )
  end

  def test_create_project_with_date_range
    title = "Amanita Research"
    summary = "The Amanita Research Project"
    project = Project.find_by(title: title)
    assert_nil(project)
    user_group = UserGroup.find_by(name: title)
    assert_nil(user_group)
    admin_group = UserGroup.find_by(name: "#{title}.admin")
    assert_nil(admin_group)
    start_date = Date.tomorrow
    end_date = start_date + 3.days

    post_requires_login(
      :create, build_params(title, summary,
                            start_date: start_date, end_date: end_date)
    )

    project = Project.find_by(title: title)
    assert_redirected_to(project_path(project.id))
    assert(project)
    assert_equal(title, project.title)
    assert_equal(summary, project.summary)
    assert_equal(start_date, project.start_date)
    assert_equal(end_date, project.end_date)
    assert_equal(rolf, project.user)
    user_group = UserGroup.find_by(name: title)
    assert(user_group)
    assert_equal([rolf], user_group.users)
    admin_group = UserGroup.find_by(name: "#{title}.admin")
    assert(admin_group)
    assert_equal([rolf], admin_group.users)
  end

  # The creator is a project admin by definition, and every other way
  # of becoming one grants "editing". Leaving the creator lower made
  # them the one admin whose observations their co-admins could not
  # edit -- in a project they set up so those people could work on it.
  def test_create_project_trusts_the_creator_with_editing
    title = "Trusting Project"

    post_requires_login(:create, build_params(title, "summary"))

    project = Project.find_by(title: title)
    assert_not_nil(project, "Cannot find Project")
    member = ProjectMember.find_by(project: project, user: rolf)
    assert_not_nil(member, "Cannot find ProjectMember")
    assert_equal("editing", member.trust_level)
    assert_flash_success([:add_project_success, :add_members_with_editing])
  end

  # A reuse pick (Images::ReuseController#update) redirects here with
  # image_id= -- the new form stages it in memory, same as a deferred
  # upload, so Create attaches it without a second pick. A new
  # project has no attached image to fall back to, so Reset stays
  # hidden even with a pick staged.
  def test_new_stages_reuse_picked_image
    image = images(:disconnected_coprinus_comatus_image)

    login("rolf")
    get(:new, params: { image_id: image.id.to_s })

    assert_response(:success)
    assert_select("input[type='hidden'][name='project[image_id]']" \
                  "[value='#{image.id}']")
    assert_select("a", text: :image_reset_pick.l, count: 0)
  end

  def test_create_project_attaches_deferred_image
    title = "Project With A Deferred Image"
    image = images(:disconnected_coprinus_comatus_image)
    params = build_params(title, "summary")
    params[:project][:image_id] = image.id.to_s

    post_requires_login(:create, params)

    project = Project.find_by(title: title)
    assert_not_nil(project, "Cannot find Project")
    assert_equal(image, project.image)
  end

  def test_create_project_logs_reused_image_as_reused
    title = "Project With A Reused Image"
    image = images(:disconnected_coprinus_comatus_image)
    params = build_params(title, "summary")
    params[:project][:image_id] = image.id.to_s

    post_requires_login(:create, params)

    project = Project.find_by(title: title)
    assert_not_nil(project, "Cannot find Project")
    assert_match(/log_image_reused/, project.rss_log.notes)
    assert_no_match(/log_image_created/, project.rss_log.notes)
  end

  # Images::Uploadable#find_existing_new_attached_image applies edited
  # copyright/license/notes to the deferred image's record, confirming
  # it's not a no-op when there's no new file.
  def test_create_project_edits_deferred_image_copyright_metadata
    title = "Project Editing A Deferred Image"
    image = images(:disconnected_coprinus_comatus_image)
    assert_equal(rolf, image.user)
    params = build_params(title, "summary")
    params[:project][:image_id] = image.id.to_s
    params[:project][:image] = {
      copyright_holder: "Edited Holder",
      "when(1i)" => "2020", "when(2i)" => "3", "when(3i)" => "4",
      license_id: licenses(:ccnc25).id.to_s,
      notes: "Edited notes"
    }

    post_requires_login(:create, params)

    project = Project.find_by(title: title)
    assert_not_nil(project, "Cannot find Project")
    assert_equal(image, project.image)
    image.reload
    assert_equal("Edited Holder", image.copyright_holder)
    assert_equal(Date.new(2020, 3, 4), image.when)
    assert_equal(licenses(:ccnc25), image.license)
    assert_equal("Edited notes", image.notes)
    assert_flash_success([:add_project_success, :add_members_with_editing])
  end

  # Reusing someone else's image must not rewrite their copyright/
  # license/notes -- the Project still attaches it, but the edit is
  # dropped and the user is warned instead of it happening silently.
  def test_create_project_cannot_edit_foreign_image_metadata
    title = "Project Reusing A Foreign Image"
    image = images(:amateur_image)
    assert_not_equal(rolf, image.user)
    original_holder = image.copyright_holder
    original_when = image.when
    original_license = image.license
    original_notes = image.notes
    params = build_params(title, "summary")
    params[:project][:image_id] = image.id.to_s
    params[:project][:image] = {
      copyright_holder: "Edited Holder",
      "when(1i)" => "2020", "when(2i)" => "3", "when(3i)" => "4",
      license_id: licenses(:ccnc25).id.to_s,
      notes: "Edited notes"
    }

    post_requires_login(:create, params)

    project = Project.find_by(title: title)
    assert_not_nil(project, "Cannot find Project")
    assert_equal(image, project.image)
    image.reload
    assert_equal(original_holder, image.copyright_holder)
    assert_equal(original_when, image.when)
    assert_equal(original_license, image.license)
    assert_equal(original_notes, image.notes)
    assert_flash_warning(
      [:runtime_image_reuse_metadata_not_editable,
       :add_project_success, :add_members_with_editing]
    )
  end

  # The file rides along with the create request, instead of
  # forwarding a previously-uploaded image's id. See the deferred-id
  # test above.
  def test_create_project_with_uploaded_file
    setup_image_dirs
    title = "Project With An Uploaded Image"
    file = Rack::Test::UploadedFile.new(
      Rails.root.join("test/images/Coprinus_comatus.jpg").to_s, "image/jpeg"
    )
    params = build_params(title, "summary")
    params[:project][:image] = {
      file: file,
      copyright_holder: "Someone Else",
      "when(1i)" => "2020", "when(2i)" => "1", "when(3i)" => "1",
      license_id: rolf.license.id.to_s
    }

    File.stub(:rename, false) do
      post_requires_login(:create, params)
    end

    project = Project.find_by(title: title)
    assert_not_nil(project, "Cannot find Project")
    image = project.image
    assert_not_nil(image, "Project should have an attached image")
    assert_equal("Someone Else", image.copyright_holder)
    assert_equal(2020, image.when.year)
    assert_equal(rolf.license, image.license)
  end

  def test_create_project_with_uploaded_file_save_failure
    setup_image_dirs
    title = "Project With A Failed Image Upload"
    file = Rack::Test::UploadedFile.new(
      Rails.root.join("test/images/Coprinus_comatus.jpg").to_s, "image/jpeg"
    )
    params = build_params(title, "summary")
    params[:project][:image] = {
      file: file, copyright_holder: "Someone Else",
      "when(1i)" => "2020", "when(2i)" => "1", "when(3i)" => "1",
      license_id: rolf.license.id.to_s
    }
    bad_image = images(:peltigera_image)

    bad_image.stub(:save, false) do
      Image.stub(:new, bad_image) do
        post_requires_login(:create, params)
      end
    end

    project = Project.find_by(title: title)
    assert_not_nil(project, "Cannot find Project")
    assert_nil(project.image)
  end

  def test_create_project_with_any_dates
    title = "Project without start or end"
    start = Time.zone.today

    post_requires_login(
      :create,
      build_params(
        title, "", start_date: start, end_date: start, dates_any: true
      )
    )

    project = Project.find_by(title: title)
    assert_redirected_to(project_path(project.id))
    assert_nil(project.start_date)
    assert_nil(project.end_date)
  end

  def test_create_project_end_before_start
    title = "Backward in Time"
    start_date = Time.zone.today
    params = build_params(
      title, "Ends before it starts",
      start_date: start_date, end_date: start_date - 1.day, dates_any: false
    )

    assert_no_difference("Project.count", "Project ends before start") do
      post_requires_login(:create, params)
    end

    assert_flash_error(
      on_fail: "Missing flash error when Project ends before it starts"
    )
    assert_nil(
      Project.find_by(title: title),
      "It chould not create a Project which ends before ti starts"
    )

    assert_form_action(
      { action: :create, id: nil },
      "Failed to return to form when Project ended before it started"
    )
  end

  def test_add_project_existing
    project = projects(:eol_project)
    add_project_helper(project.title,
                       "The Entoloma On Line Project")
  end

  def test_add_project_empty_name
    add_project_helper("", "The Empty Project")
  end

  def test_add_project_existing_user_group
    add_project_helper("reviewers", "Journal Reviewers")
  end

  def test_add_project_existing_admin_group
    add_project_helper("The Test Coverage Project", "")
  end

  # The legacy /projects/:id/edit URL now redirects to the canonical
  # /projects/:id/admin (Admin tab Details sub-tab). Issue #4148.
  def test_edit_project_redirects_to_admin
    project = projects(:two_list_project)
    assert(project.user == mary && !project.admin?(rolf),
           "Test needs different fixtures")
    params = { id: project.id.to_s }

    login(mary.login)
    get(:edit, params: params)

    assert_redirected_to(project_admin_path(project_id: project.id))
  end

  def test_edit_project_empty_name
    edit_project_helper("", projects(:rolf_project))
  end

  def test_edit_project_existing
    edit_project_helper(projects(:bolete_project).title,
                        projects(:rolf_project))
  end

  def test_update_project
    title = "EOL Project"
    summary = "This has become the Entoloma On Line project"
    project = Project.find_by(title: title)
    assert(project)
    assert_not_equal(summary, project.summary)
    assert_not(project.open_membership)
    start_date = Time.zone.today
    end_date = start_date + 4.days
    params =
      build_params(title, summary,
                   start_date: start_date, end_date: end_date)

    params[:project][:open_membership] = true
    params[:id] = project.id

    put_requires_user(:update, { action: :show }, params)

    project = Project.find_by(title: title)
    assert_redirected_to(project_path(project.id))
    assert(project)
    assert_equal(summary, project.summary)
    assert(project.open_membership)
    assert_equal(start_date, project.start_date)
    assert_equal(end_date, project.end_date)
  end

  # Replacing a project's existing image (not removing it, not
  # attaching its first one) is the only path that logs via
  # log_create_for/log_reuse_for rather than log_remove_from.
  def test_update_project_replaces_existing_image
    project = projects(:eol_project)
    new_image = images(:disconnected_coprinus_comatus_image)
    assert_not_equal(new_image, project.image)
    params = build_params(project.title, project.summary.to_s)
    params[:id] = project.id
    params[:project][:image_id] = new_image.id.to_s

    put_requires_user(:update, { action: :show }, params)

    project.reload
    assert_equal(new_image, project.image)
  end

  # A failed replacement upload must not clear the banner that's
  # already there -- only an explicitly blank image_id does that.
  def test_update_project_failed_replacement_upload_preserves_image
    setup_image_dirs
    project = projects(:eol_project)
    existing_image = project.image
    assert_not_nil(existing_image)

    file = Rack::Test::UploadedFile.new(
      Rails.root.join("test/images/Coprinus_comatus.jpg").to_s, "image/jpeg"
    )
    params = build_params(project.title, project.summary.to_s)
    params[:id] = project.id
    params[:project][:image_id] = existing_image.id.to_s
    params[:project][:image] = {
      file: file, copyright_holder: "Someone Else",
      "when(1i)" => "2020", "when(2i)" => "1", "when(3i)" => "1",
      license_id: rolf.license.id.to_s
    }
    bad_image = images(:peltigera_image)

    bad_image.stub(:save, false) do
      Image.stub(:new, bad_image) do
        put_requires_user(:update, { action: :show }, params)
      end
    end

    project.reload
    assert_equal(existing_image, project.image)
  end

  # A reused image's edited copyright metadata must not persist when
  # the rest of the submission fails validation.
  def test_update_project_invalid_does_not_persist_copyright_edit
    project = projects(:eol_project)
    image = images(:disconnected_coprinus_comatus_image)
    assert_equal(project.user, image.user)
    original_holder = image.copyright_holder
    start_date = Time.zone.today
    params = build_params(
      project.title, project.summary,
      start_date: start_date, end_date: start_date - 1.day, dates_any: false
    ).merge(id: project.id)
    params[:project][:image_id] = image.id.to_s
    params[:project][:image] = {
      copyright_holder: "Edited Holder",
      "when(1i)" => image.when.year.to_s, "when(2i)" => image.when.month.to_s,
      "when(3i)" => image.when.day.to_s, license_id: image.license_id.to_s,
      notes: image.notes.to_s
    }

    login(project.user.login)
    patch(:update, params: params)

    assert_unprocessable
    assert_equal(original_holder, image.reload.copyright_holder)
  end

  # Same gap as the Profile form's test_update_invalid_user_keeps_reset_
  # for_staged_image -- the Reset link staged by an image pick must
  # survive the invalid re-render, not just the initial GET.
  def test_update_project_invalid_keeps_reset_for_staged_image
    project = projects(:eol_project)
    other_image = images(:disconnected_coprinus_comatus_image)
    start_date = Time.zone.today
    params = build_params(
      project.title, project.summary,
      start_date: start_date, end_date: start_date - 1.day, dates_any: false
    ).merge(id: project.id)
    params[:project][:image_id] = other_image.id.to_s

    login(project.user.login)
    patch(:update, params: params)

    assert_unprocessable
    assert_select("a[href=?]",
                  project_admin_path(project_id: project.id),
                  { text: :image_reset_pick.l },
                  "Reset link should be offered")
  end

  def test_update_project_end_before_start
    proj = projects(:pinned_date_range_project)
    start_date = Time.zone.today
    params = build_params(
      proj.title, proj.summary,
      start_date: start_date, end_date: start_date - 1.day, dates_any: false
    ).merge(id: proj.id)

    login(proj.user.login)
    patch(:update, params: params)

    assert_flash_error(
      on_fail: "Missing flash error when Project ends before it starts"
    )
    # On validation failure the Admin/Details page is re-rendered so
    # the user can correct the dates without leaving the Admin tab.
    assert_select("input[name='project[title]']", true,
                  "Form should be re-rendered after validation failure")
    assert_unprocessable
    assert_select("form[data-turbo='true']")
  end

  def test_destroy_project
    project = projects(:bolete_project)
    assert(project)
    user_group = project.user_group
    assert(user_group)
    admin_group = project.admin_group
    assert(admin_group)
    drafts = NameDescription.where(source_name: project.title)
    project_draft_count = drafts.length
    assert(project_draft_count.positive?)
    params = { id: project.id.to_s }
    requires_user(:destroy, { action: :show }, params, "dick")
    assert_redirected_to(projects_path)
    assert_raises(ActiveRecord::RecordNotFound) do
      project = Project.find(project.id)
    end
    assert_raises(ActiveRecord::RecordNotFound) do
      user_group = UserGroup.find(user_group.id)
    end
    assert_raises(ActiveRecord::RecordNotFound) do
      admin_group = UserGroup.find(admin_group.id)
    end
    n = NameDescriptionAdmin.
        where(user_group: [admin_group.id, user_group.id]).count
    assert_equal(
      0, n,
      "Project admin/user group has been destroyed, " \
      "no name descriptions should refer to it to set admin privileges."
    )
    n = NameDescriptionWriter.
        where(user_group: [admin_group.id, user_group.id]).count
    assert_equal(
      0, n,
      "Project admin/user group has been destroyed, " \
      "no name descriptions should refer to it to set write permissions."
    )
    n = NameDescriptionReader.
        where(user_group: [admin_group.id, user_group.id]).count
    assert_equal(
      0, n,
      "Project admin/user group has been destroyed, " \
      "no name descriptions should refer to it to set read permissions."
    )
    drafts.each do |draft|
      assert_not_equal(
        :project, draft.reload.source_type,
        "Project destruction failed to reset NameDescription's source_type"
      )
    end
  end

  def test_destroy_project_other
    destroy_project_helper(projects(:bolete_project), rolf)
  end

  # prove that mere member cannot destroy project
  def test_destroy_project_member
    project = projects(:rolf_project)
    member = users(:katrina)
    assert(
      project.member?(member) && project.user != member &&
      !project.admin?(member) &&
      NameDescription.where(source_name: project.title).any?,
      "Bad fixtures: member must be project member, but not owner or admin " \
      "and project must be the source of a NameDescription"
    )

    destroy_project_helper(project, katrina)
  end

  def test_changing_project_name
    proj = projects(:eol_project)
    login("rolf")
    params = build_params("New Project", "New Summary")
    params[:id] = projects(:eol_project).id

    put(:update, params: params)

    assert_flash_success
    proj = proj.reload
    assert_equal("New Project", proj.title)
    assert_equal("New Summary", proj.summary)
  end

  def test_user_group_save_fail
    title = "Bad User Group"
    # Every UserGroup.new inside the controller (one for members, one
    # for admins -- two distinct new records, matching production)
    # gets save stubbed false, rather than aliasing both calls to one
    # shared, already-persisted fixture: that would make both
    # group-creation paths insert the same user into the same
    # user_group_users row, hitting the unique index (#5636) in a way
    # production's two UserGroup.new calls would not.
    stub_save_false_on(UserGroup) do
      post_requires_login(:create, build_params(title, title))
      assert_nil(Project.find_by(title: title))
    end
  end

  def test_good_location
    where = locations(:albion).name
    title = "#{where} Project"
    params = build_params(title, title)
    params[:project][:place_name] = where
    post_requires_login(:create, params)
    project = Project.find_by(title: title)
    assert_equal(project.location.name, where)
  end

  def test_add_project_member
    title = "Great Project"
    params = build_params(title, title)
    post_requires_login(:create, params)
    project = Project.find_by(title: title)
    assert_equal(1, project.project_members.count)
  end

  def test_bad_location
    where = "This is a bad place"
    title = "#{where} Project"
    params = build_params(title, title)
    params[:project][:place_name] = where
    post_requires_login(:create, params)
    assert_nil(Project.find_by(title: title))
  end

  # A narrower version of #2248: a title/group-name conflict never
  # reaches create_project (and thus never sets @raw_place_name) --
  # the entered location used to revert to blank on this reload even
  # though the failure had nothing to do with it.
  def test_create_project_blank_title_preserves_entered_location
    where = "Springvale, Wyoming, USA"
    params = build_params("", "a summary")
    params[:project][:place_name] = where
    post_requires_login(:create, params)

    assert_select("input[name='project[place_name]'][value=?]", where)
  end

  # A dubious place_name reloads with the entered title/place_name
  # intact and an approved_where hidden field, matching every other
  # model with this confirm flow.
  #
  # Also covers ProjectsController::Creation#cleanup_failed_project_creation
  # as a Turbo re-render path: a separate call site from #create's
  # early guard clauses, reached once creation has started (member/
  # admin UserGroups created) and then fails on the location lookup.
  # Needs render_new_view_invalid (422 + data-turbo="true"), not a
  # plain 200 (see .claude/rules/turbo_submit_forms.md).
  def test_create_project_dubious_place_name_preserves_entries_and_confirms
    where = "Old Rd, Ohio, USA"
    title = "Dubious Location Project"
    params = build_params(title, "a summary")
    params[:project][:place_name] = where
    login(rolf.login)

    post(:create, params: params)
    assert_nil(Project.find_by(title: title))
    assert_unprocessable
    assert_select("form[data-turbo='true']")
    assert_select("#dubious_location_messages")
    assert_select("input[name='project[title]'][value=?]", title)
    assert_select("input[name='project[place_name]'][value=?]", where)
    assert_select("input[name='approved_where'][value=?]", where)

    post(:create, params: params.merge(approved_where: where))
    project = Project.find_by(title: title)
    assert_not_nil(project)
    assert_nil(project.location)
    assert_redirected_to(
      new_location_path(where: where, set_project: project.id)
    )
  end

  # A clean name with no exact Location match isn't dubious -- Project
  # can't create a new Location inline (no bounding-box UI), so it
  # saves without one and sends the user to build it, the same
  # offramp herbaria/profile use on their own no-match path.
  def test_create_project_clean_unmatched_location_redirects_to_new_location
    where = "Springvale, Wyoming, USA"
    title = "Clean Unmatched Location Project"
    params = build_params(title, "a summary")
    params[:project][:place_name] = where
    post_requires_login(:create, params)

    project = Project.find_by(title: title)
    assert_not_nil(project)
    assert_nil(project.location)
    assert_redirected_to(
      new_location_path(where: where, set_project: project.id)
    )
  end

  # Same #2248 regression, on the update/edit path (Validators#valid_where
  # shares the bug with Creation#find_location).
  def test_update_project_dubious_place_name_preserves_entries_and_confirms
    where = "Old Rd, Ohio, USA"
    project = projects(:eol_project)
    params = build_params(project.title, project.summary)
    params[:id] = project.id
    params[:project][:place_name] = where
    login(rolf.login)

    put(:update, params: params)
    assert_nil(project.reload.location)
    assert_select("#dubious_location_messages")
    assert_select("input[name='project[title]'][value=?]", project.title)
    assert_select("input[name='project[place_name]'][value=?]", where)
    assert_select("input[name='approved_where'][value=?]", where)

    put(:update, params: params.merge(approved_where: where))
    assert_nil(project.reload.location)
    assert_redirected_to(
      new_location_path(where: where, set_project: project.id)
    )
  end

  def test_update_project_clean_unmatched_location_redirects_to_new_location
    where = "Springvale, Wyoming, USA"
    project = projects(:eol_project)
    params = build_params(project.title, project.summary)
    params[:id] = project.id
    params[:project][:place_name] = where
    login(rolf.login)

    put(:update, params: params)
    assert_nil(project.reload.location)
    assert_redirected_to(
      new_location_path(where: where, set_project: project.id)
    )
  end

  def test_project_save_fail
    title = "Bad Project"
    project = projects(:eol_project)
    project.stub(:save, false) do
      Project.stub(:new, project) do
        post_requires_login(:create, build_params(title, title))
        assert_nil(Project.find_by(title: title))
      end
    end
  end

  def test_project_destroy_fail
    project = projects(:eol_project)
    # `find_or_goto_index` uses `Project.show_includes.find_by`, and
    # the destroy refetches via `Project.find` — stub both paths so
    # the controller sees our destroy-mocked instance.
    project.stub(:destroy, false) do
      Project.stub(:show_includes, Project) do
        Project.stub(:find_by, project) do
          Project.stub(:find, project) do
            project_id = project.id
            params = { id: project_id.to_s }
            requires_user(:destroy, { action: :show }, params, "rolf")
            assert_flash_error
          end
        end
      end
    end
  end

  def test_fail_update
    params = build_params("Bad update", "Bad update")
    params[:id] = 1
    login
    project = projects(:eol_project)
    project.stub(:update, false) do
      Project.stub(:find, project) do
        put(:update, params: params)
      end
    end
  end

  def test_index_sort_options_includes_recent_observation
    assert_includes(ProjectsController.new.index_sort_options,
                    ["recent_observation", :sort_by_recent_observation.l])
  end

  # --- alert subscriptions ---------------------------------------------
  #
  # Each admin of a project that watches taxa in places says whether
  # to be emailed, on the same form as everything else (#5416, #5721).

  def alertable_project
    projects(:rare_fungi_project)
  end

  def update_params_for(project, **extra)
    params = build_params(project.title, project.summary.to_s)
    params[:id] = project.id
    params.merge(extra)
  end

  # Adding what matches without anyone starting it is the project's
  # setting now, not one external site's (#5853).
  def test_an_admin_turns_automatic_adding_on
    project = alertable_project
    admin = project.admin_group.users.first
    assert_not(project.add_automatically)
    login(admin.login)
    params = update_params_for(project)
    params[:project][:add_automatically] = "1"

    put(:update, params: params)

    assert(project.reload.add_automatically,
           "Saving with the box ticked should turn it on")
  end

  def test_an_admin_turns_automatic_adding_off
    project = alertable_project
    project.update!(add_automatically: true)
    admin = project.admin_group.users.first
    login(admin.login)
    params = update_params_for(project)
    params[:project][:add_automatically] = "0"

    put(:update, params: params)

    assert_not(project.reload.add_automatically,
               "Saving with the box unticked should turn it off")
  end

  def test_saving_the_project_subscribes_the_admin
    project = alertable_project
    admin = project.admin_group.users.first
    login(admin.login)

    put(:update, params: update_params_for(project, alert_subscription: "1"))

    assert(project.reload.alerts?(admin),
           "Saving with the box ticked should subscribe the admin")
  end

  # An unticked box submits the hidden "0".
  def test_saving_the_project_unsubscribes_the_admin
    project = alertable_project
    admin = project.admin_group.users.first
    project.alerts_for(admin, true)
    login(admin.login)

    put(:update, params: update_params_for(project, alert_subscription: "0"))

    assert_not(project.reload.alerts?(admin),
               "Saving with the box unticked should unsubscribe the admin")
  end

  # Saving the form from a page that never showed the checkbox leaves
  # whoever is subscribed alone.
  def test_saving_without_the_checkbox_changes_nothing
    project = alertable_project
    admin = project.admin_group.users.first
    project.alerts_for(admin, true)
    login(admin.login)

    put(:update, params: update_params_for(project))

    assert(project.reload.alerts?(admin),
           "A form with no subscription field should not unsubscribe")
  end

  # Stub `klass.new(*args)` so every instance built inside the
  # controller has `save` returning false. MiniTest's `stub` can't do
  # "any_instance" -- intercept the constructor and stub each
  # instance after it's built, so distinct calls still get distinct
  # objects (see test_user_group_save_fail).
  def stub_save_false_on(klass)
    original_new = klass.method(:new)
    klass.define_singleton_method(:new) do |*args, **kwargs|
      obj = original_new.call(*args, **kwargs)
      obj.define_singleton_method(:save) { |*| false }
      obj
    end
    yield
  ensure
    klass.singleton_class.remove_method(:new)
  end
end
