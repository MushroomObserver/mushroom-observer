# frozen_string_literal: true

require("test_helper")

module Projects
  class AdminControllerTest < FunctionalTestCase
    setup do
      @controller = Projects::AdminController.new
      @project = projects(:eol_project)
      @admin = users(:rolf) # eol_project owner
      @non_admin = users(:katrina) # not in eol_admins
    end

    def test_show_renders_for_project_admin
      login(@admin.login)
      get(:show, params: { project_id: @project.id })

      assert_response(:success)
      # Details sub-tab embeds the project edit form
      assert_select("form[action=?]", project_path(@project.id),
                    true, "Edit form should be present")
      assert_select("input[name='project[title]'][value=?]",
                    @project.title, true,
                    "Title field should be pre-filled")
      # Sub-tabs link to Members and Aliases
      assert_select("a[href=?]",
                    project_members_path(@project.id),
                    true, "Members sub-tab should link to members page")
      assert_select("a[href=?]",
                    project_aliases_path(project_id: @project.id),
                    true, "Aliases sub-tab should link to aliases page")
      assert_select("a[href=?]",
                    field_slips_path(project: @project.id),
                    true, "Field Slips sub-tab should link to field slips")
      # Danger Zone with Delete Project
      assert_select("#project_danger_zone", true,
                    "Danger Zone section should be present")
    end

    def test_show_renders_admin_subtabs_with_details_active
      login(@admin.login)
      get(:show, params: { project_id: @project.id })

      assert_response(:success)
      assert_select("#project_admin_subtabs .nav-link.active",
                    { text: :show_project_admin_details_tab.l },
                    "Details sub-tab should be marked active")
    end

    def test_show_form_has_dirty_form_controller
      login(@admin.login)
      get(:show, params: { project_id: @project.id })

      assert_response(:success)
      assert_select("form[data-controller~='dirty-form']", true,
                    "Edit form should have the dirty-form Stimulus controller")
    end

    def test_show_redirects_non_admin
      login(@non_admin.login)
      get(:show, params: { project_id: @project.id })

      assert_redirected_to(project_path(@project.id))
      assert_flash_error
    end

    # Exercises the user_defaults branch of compute_image_ivars
    # for a project that has no banner image set. A reuse pick staged
    # on top of that has nothing to reset back to, so Reset stays
    # hidden even though a pick is staged.
    def test_show_renders_for_imageless_project
      project = projects(:empty_project)
      assert_nil(project.image, "Test needs a project with no image")
      other_image = images(:disconnected_coprinus_comatus_image)
      login(project.user.login)
      get(:show, params: { project_id: project.id,
                           image_id: other_image.id.to_s })

      assert_response(:success)
      assert_select("form[action=?]", project_path(project.id))
      assert_select("a", text: :image_reset_pick.l, count: 0)
    end

    # A project that already has a banner image offers Reset once a
    # reuse pick is staged over it, so the pick can be dropped without
    # saving.
    def test_show_offers_reset_when_image_and_pick_staged
      assert_not_nil(@project.image, "Test needs a project with an image")
      other_image = images(:disconnected_coprinus_comatus_image)
      login(@admin.login)
      get(:show, params: { project_id: @project.id,
                           image_id: other_image.id.to_s })

      assert_response(:success)
      assert_select("a[href=?]", project_admin_path(project_id: @project.id),
                    { text: :image_reset_pick.l },
                    "Reset link should be offered")
    end

    # A stale/tampered image_id that doesn't resolve to any Image
    # must leave the project's current banner alone, not clear it.
    def test_show_stale_image_id_does_not_clear_current_image
      assert_not_nil(@project.image, "Test needs a project with an image")
      login(@admin.login)
      get(:show, params: { project_id: @project.id,
                           image_id: "999999999" })

      assert_response(:success)
      assert_select("input[name='project[image_id]'][value=?]",
                    @project.image_id.to_s)
      assert_select("a", text: :image_reset_pick.l, count: 0)
    end

    def test_show_requires_login
      get(:show, params: { project_id: @project.id })

      assert_redirected_to(new_account_login_path)
    end

    # The checkbox is how each admin says whether to be emailed
    # (#5416, #5721). It sits in the project form, so Save Edits
    # carries it.
    def test_an_alertable_project_offers_the_admin_a_checkbox
      project = projects(:rare_fungi_project)
      login(project.admin_group.users.first.login)

      get(:show, params: { project_id: project.id })

      assert_select("form[action=?]", project_path(project.id)) do
        assert_select("input[type=checkbox][name=?]", "alert_subscription")
      end
    end

    # A project that watches no taxa in no particular place has nothing
    # to alert about, so an admin is offered nothing to decide.
    def test_a_project_without_targets_offers_nothing
      login(@project.admin_group.users.first.login)

      get(:show, params: { project_id: @project.id })

      assert_select("input[name=?]", "alert_subscription", count: 0)
    end
  end
end
