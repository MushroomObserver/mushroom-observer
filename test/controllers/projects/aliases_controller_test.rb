# frozen_string_literal: true

require("test_helper")

module Projects
  class AliasesControllerTest < FunctionalTestCase
    setup do
      @controller = Projects::AliasesController.new
      @project = projects(:eol_project)
      @project_alias = project_aliases(:one)
      @user = users(:rolf)
      login
    end

    def test_index_returns_all_project_aliases
      get(:index, params: { project_id: @project.id })
      assert_response(:success)
      assert_not_nil(assigns(:project_aliases))
      url = "/projects/#{@project.id}/aliases/#{@project_alias.id}/edit"
      assert_select("table.table-project-members") do
        # sr-only label inside the icon-only edit link — more
        # descriptive than the prior `:edit.ti` for accessibility.
        assert_select("a[href='#{url}']", text: /Edit Project Alias/)
      end
    end

    def test_index_has_correct_location_names
      login("roy")
      location = ProjectAlias.find_by(target_type: "Location",
                                      project: @project).target
      assert_not_equal(location.name, location.display_name(roy))
      get(:index, params: { project_id: @project.id })
      assert_response(:success)
      assert_not_nil(assigns(:project_aliases))
      assert_select_text_includes("#index_project_alias_table",
                                  location.display_name(roy))
    end

    def test_show_displays_the_requested_project_alias
      get(:show, params: { project_id: @project.id, id: @project_alias.id })
      assert_response(:success)
      assert_equal(@project_alias, assigns(:project_alias))
    end

    def test_new_displays_form_for_new_project_alias
      get(:new, params: { project_id: @project.id })
      assert_response(:success)
      assert_not_nil(assigns(:project_alias))
    end

    def test_new_can_use_turbo_for_new_project_alias
      get(:new, params: { project_id: @project.id }, format: :turbo_stream)
      assert_response(:success)
      assert_not_nil(assigns(:project_alias))
    end

    def test_new_denied_for_non_admin
      login("dick")
      get(:new, params: { project_id: @project.id })
      assert_redirected_to(project_aliases_path(project_id: @project.id))
      assert_flash(:project_alias_must_be_admin)
    end

    def test_new_denied_for_member_who_is_not_admin
      login("katrina")
      get(:new, params: { project_id: @project.id })
      assert_redirected_to(project_aliases_path(project_id: @project.id))
      assert_flash(:project_alias_must_be_admin)
    end

    def test_create_denied_for_non_admin
      login("dick")
      assert_no_difference("ProjectAlias.count") do
        post(:create, params: {
               project_id: @project.id,
               project_alias: {
                 name: "Hijacked",
                 project_id: @project.id,
                 target_type: "User",
                 target_id: users(:rolf).id
               }
             })
      end
      assert_redirected_to(project_aliases_path(project_id: @project.id))
      assert_flash(:project_alias_must_be_admin)
    end

    def test_edit_allowed_in_admin_mode_for_non_admin
      make_admin("dick")
      get(:edit, params: { project_id: @project.id, id: @project_alias.id })
      assert_response(:success)
      assert_equal(@project_alias, assigns(:project_alias))
    end

    def test_edit_displays_form_to_edit_project_alias
      get(:edit, params: { project_id: @project.id, id: @project_alias.id })
      assert_response(:success)
      assert_equal(@project_alias, assigns(:project_alias))
    end

    def test_edit_denied_for_non_admin
      login("dick")
      get(:edit, params: { project_id: @project.id, id: @project_alias.id })
      assert_redirected_to(project_aliases_path(project_id: @project.id))
      assert_flash(:project_alias_must_be_admin)
    end

    def test_edit_denied_for_member_who_is_not_admin
      login("katrina")
      get(:edit, params: { project_id: @project.id, id: @project_alias.id })
      assert_redirected_to(project_aliases_path(project_id: @project.id))
      assert_flash(:project_alias_must_be_admin)
    end

    def test_edit_can_use_turbo_to_edit_project_alias
      get(:edit, params: { project_id: @project.id, id: @project_alias.id,
                           format: :turbo_stream })
      assert_response(:success)
      assert_equal(@project_alias, assigns(:project_alias))
    end

    def test_create_creates_new_project_alias_with_valid_location
      assert_difference("ProjectAlias.count") do
        post(:create, params: {
               project_id: @project.id,
               project_alias: {
                 name: "Walk 2",
                 project_id: @project.id,
                 target_type: "Location",
                 location_id: locations(:albion).id,
                 modal: "true"
               }
             }, format: :turbo_stream)
      end

      assert_select(
        "turbo-stream[action='replace']" \
        "[target='#{Views::Controllers::Projects::Aliases::Table::TABLE_ID}']"
      )
    end

    def test_create_creates_new_project_alias_with_valid_user
      assert_difference("ProjectAlias.count") do
        post(:create, params: {
               project_id: @project.id,
               project_alias: {
                 name: "RS2",
                 project_id: @project.id,
                 target_type: "User",
                 target_id: users(:rolf).id
               }
             })
      end

      assert_redirected_to(project_aliases_path(
                             project_id: ProjectAlias.last.project_id
                           ))
    end

    def test_create_project_alias_for_a_participant
      andrew = participants(:karwowski_participant)
      post(:create, params: {
             project_id: @project.id,
             project_alias: { name: "AK", target_type: "Participant",
                              participant_id: andrew.id,
                              user_id: "", location_id: "" }
           })

      created = ProjectAlias.find_by(project: @project, name: "AK")
      assert_not_nil(created, "Cannot find the new alias")
      assert_equal(andrew, created.target)
    end

    # Every panel submits its id; the target type picks which one counts.
    def test_create_uses_the_id_for_the_target_type
      post(:create, params: {
             project_id: @project.id,
             project_alias: { name: "Walk 9", target_type: "Location",
                              location_id: locations(:albion).id,
                              user_id: users(:rolf).id, participant_id: "" }
           })

      created = ProjectAlias.find_by(project: @project, name: "Walk 9")
      assert_equal(locations(:albion), created.target)
    end

    def test_create_with_valid_user_login
      assert_difference("ProjectAlias.count") do
        post(:create, params: {
               project_id: @project.id,
               project_alias: {
                 name: "RS2",
                 project_id: @project.id,
                 target_type: "User",
                 term: users(:rolf).login
               }
             })
      end

      assert_redirected_to(project_aliases_path(
                             project_id: ProjectAlias.last.project_id
                           ))
    end

    def test_create_with_invalid_user_login
      term = "No Such User"
      assert_difference("ProjectAlias.count", 0) do
        post(:create, params: {
               project_id: @project.id,
               project_alias: {
                 name: "RS2",
                 project_id: @project.id,
                 target_type: "User",
                 term:
               }
             })
      end

      assert_flash(:project_alias_no_match, target_type: "User", term:)
    end

    # Regression: project_id must come from the authorized top-level
    # route param, not the nested project_alias[project_id] -- a
    # mismatched nested value used to let the alias get created under
    # a project the user isn't an admin of.
    def test_create_ignores_mismatched_nested_project_id
      other_project = projects(:bolete_project)
      assert_not(other_project.is_admin?(@user))

      assert_difference("ProjectAlias.count") do
        post(:create, params: {
               project_id: @project.id,
               project_alias: {
                 name: "RS3",
                 project_id: other_project.id,
                 target_type: "User",
                 target_id: users(:rolf).id
               }
             })
      end

      created = ProjectAlias.find_by(name: "RS3")
      assert_not_nil(created, "Cannot find ProjectAlias")
      assert_equal(@project.id, created.project_id)
    end

    def test_create_renders_new_template_with_invalid_params
      project_id = @project.id
      post(:create, params: {
             project_id:,
             project_alias: { name: "", project_id: } # Invalid params
           })

      assert_unprocessable
      assert_select("form[data-turbo='true']")
    end

    def test_update_modifies_project_alias_with_valid_params
      project_id = @project.id
      patch(:update, params: {
              project_id:,
              id: @project_alias.id,
              project_alias: { name: "Updated Name", project_id: }
            })

      assert_redirected_to(project_aliases_path(
                             project_id: @project_alias.project_id
                           ))
      assert_equal("Updated Name", @project_alias.reload.name)
    end

    # Regression: project_id isn't a permitted update param, so a
    # request can't reassign an alias to a different project --
    # must_be_admin! only authorizes against the alias's current
    # project, not whatever project_id the request submits.
    def test_update_ignores_project_id_reassignment_attempt
      other_project = projects(:bolete_project)
      project_id = @project.id
      patch(:update, params: {
              project_id:,
              id: @project_alias.id,
              project_alias: { name: "Updated Name",
                               project_id: other_project.id }
            })

      assert_redirected_to(project_aliases_path(project_id:))
      @project_alias.reload
      assert_equal("Updated Name", @project_alias.name)
      assert_equal(@project.id, @project_alias.project_id)
    end

    def test_update_renders_edit_template_with_invalid_params
      project_id = @project.id
      patch(:update, params: {
              project_id:,
              id: @project_alias.id,
              project_alias: { name: "", project_id: } # Invalid params
            })

      assert_unprocessable
      # Regression: #update didn't set @project before re-rendering the
      # edit page on validation failure, so the project banner (which
      # renders nothing at all without a project) silently disappeared.
      assert_select("#project_tabs")
      assert_select("form[data-turbo='true']")
    end

    def test_update_denied_for_non_admin
      login("dick")
      project_id = @project.id
      patch(:update, params: {
              project_id:,
              id: @project_alias.id,
              project_alias: { name: "Hijacked", project_id: }
            })

      assert_redirected_to(project_aliases_path(project_id:))
      assert_flash(:project_alias_must_be_admin)
      assert_not_equal("Hijacked", @project_alias.reload.name)
    end

    def test_update_denied_for_member_who_is_not_admin
      login("katrina")
      project_id = @project.id
      patch(:update, params: {
              project_id:,
              id: @project_alias.id,
              project_alias: { name: "Hijacked", project_id: }
            })

      assert_redirected_to(project_aliases_path(project_id:))
      assert_flash(:project_alias_must_be_admin)
      assert_not_equal("Hijacked", @project_alias.reload.name)
    end

    def test_update_can_use_turbo_to_modify_project_alias
      project_id = @project.id
      patch(:update, params: {
              project_id:,
              id: @project_alias.id,
              project_alias: { name: "Updated Name", project_id:,
                               modal: "true" }
            }, format: :turbo_stream)

      assert_select(
        "turbo-stream[action='replace']" \
        "[target='#{Views::Controllers::Projects::Aliases::Table::TABLE_ID}']"
      )
      assert_equal("Updated Name", @project_alias.reload.name)
    end

    def test_update_using_turbo_with_invalid_params
      project_id = @project.id
      patch(:update, params: {
              project_id:,
              id: @project_alias.id,
              # Invalid params
              project_alias: { name: "", project_id:, modal: "true" }
            }, format: :turbo_stream)

      assert_response(:success)
    end

    def test_destroy_denied_for_non_admin
      login("dick")
      assert_no_difference("ProjectAlias.count") do
        delete(:destroy,
               params: { project_id: @project.id, id: @project_alias.id })
      end

      assert_redirected_to(project_aliases_path(project_id: @project.id))
      assert_flash(:project_alias_must_be_admin)
    end

    def test_destroy_denied_for_member_who_is_not_admin
      login("katrina")
      assert_no_difference("ProjectAlias.count") do
        delete(:destroy,
               params: { project_id: @project.id, id: @project_alias.id })
      end

      assert_redirected_to(project_aliases_path(project_id: @project.id))
      assert_flash(:project_alias_must_be_admin)
    end

    def test_destroy_removes_the_project_alias
      assert_difference("ProjectAlias.count", -1) do
        delete(:destroy,
               params: { project_id: @project.id, id: @project_alias.id })
      end

      assert_redirected_to(project_aliases_path(project_id: @project.id))
    end

    def test_destroy_can_use_turbo_to_remove_the_project_alias
      assert_difference("ProjectAlias.count", -1) do
        delete(:destroy,
               params: { project_id: @project.id, id: @project_alias.id,
                         format: :turbo_stream })
      end

      assert_select(
        "turbo-stream[action='replace']" \
        "[target='#{Views::Controllers::Projects::Aliases::Table::TABLE_ID}']"
      )
    end
  end
end
