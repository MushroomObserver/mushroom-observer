# frozen_string_literal: true

require("test_helper")

module Projects
  # Whether iNaturalist imports arrive for a project without anyone
  # starting them (#5853).
  class AutoImportsControllerTest < FunctionalTestCase
    setup do
      @controller = Projects::AutoImportsController.new
      @project = projects(:eol_project)
      @inat = external_sites(:inaturalist)
    end

    # A row the count leaves able to import, which is what the switch
    # rests on.
    def importing_site(**args)
      ProjectExternalSite.create!(project: @project, external_site: @inat,
                                  remote_project_id: "303327",
                                  remote_project_name: "2026 NAMA Yoop",
                                  importing: true, **args)
    end

    def running_import
      InatImport.create!(user: users(:dick), project_id: @project.id,
                         import_others: true, state: "Importing",
                         imported_count: 143)
    end

    def make_admin(login)
      @project.add_administrator(users(login))
      login(login)
    end

    def params
      { project_id: @project.id }
    end

    # The modal opens before iNaturalist has answered, so it opens on
    # the spinner and asks.
    def test_the_on_modal_opens_waiting_for_a_count
      site = importing_site
      make_admin("dick")

      assert_enqueued_with(job: InatCandidateCountJob, args: [site]) do
        get(:confirm_on, params: params, format: :turbo_stream)
      end

      assert_response(:success)
      assert_select("#modal_project_auto_import_on")
      assert_select("#auto_import_decision",
                    text: /#{:project_auto_import_counting.l}/)
    end

    def test_the_off_modal_says_nothing_is_running
      importing_site(auto_import: true)
      make_admin("dick")
      get(:confirm_off, params: params, format: :turbo_stream)

      assert_response(:success)
      assert_select("#modal_project_auto_import_off")
      assert_select("button", text: :project_auto_import_off_confirm.l)
      assert_select("button",
                    { text: :project_auto_import_off_and_stop.l,
                      count: 0 })
      # This modal is the confirmation; a second one opens behind it.
      assert_select("form[data-turbo-confirm]", count: 0)
    end

    # With an import running a project admin chooses what becomes of it.
    def test_the_off_modal_offers_to_stop_a_running_import
      importing_site(auto_import: true)
      running_import
      make_admin("dick")
      get(:confirm_off, params: params, format: :turbo_stream)

      assert_select("button",
                    text: :project_auto_import_off_and_stop.l)
      assert_select("button",
                    text: :project_auto_import_off_and_finish.l)
      assert_select("#modal_project_auto_import_off p",
                    text: /143/)
      # The header's X closes the modal; a Cancel would repeat it.
      assert_select(".modal-footer [data-dismiss='modal']", count: 0)
    end

    def test_turning_it_on_starts_an_import
      site = importing_site
      make_admin("dick")

      assert_enqueued_with(job: InatAutoImportStartJob, args: [site]) do
        post(:create, params: params)
      end

      assert(site.reload.auto_import?)
      assert_flash_success
    end

    # Unattended importing rests on the count, so a row the count
    # leaves unable to import has nothing to turn on.
    def test_a_row_that_cannot_import_refuses_the_switch
      site = ProjectExternalSite.create!(
        project: @project, external_site: @inat,
        remote_project_id: "303327", remote_project_name: "2026 NAMA Yoop"
      )
      make_admin("dick")

      assert_no_enqueued_jobs(only: InatAutoImportStartJob) do
        post(:create, params: params)
      end

      assert_not(site.reload.auto_import?)
      assert_flash_error
    end

    def test_turning_it_off_leaves_a_running_import_alone
      site = importing_site(auto_import: true)
      import = running_import
      make_admin("dick")
      delete(:destroy, params: params)

      assert_not(site.reload.auto_import?)
      assert_not(import.reload.canceled?)
    end

    # Off first, then the stop: a cycle landing between the two would
    # clear the flag and carry on.
    def test_turning_it_off_can_stop_a_running_import
      site = importing_site(auto_import: true)
      import = running_import
      make_admin("dick")
      delete(:destroy, params: params.merge(stop: "1"))

      assert_not(site.reload.auto_import?)
      assert(import.reload.canceled?)
    end

    def test_a_project_without_inat_settings_has_nothing_to_turn_on
      make_admin("dick")
      post(:create, params: params)

      assert_flash_error
      assert_redirected_to(
        project_external_sites_path(project_id: @project.id)
      )
    end

    def test_only_a_project_admin_may_turn_it_on
      importing_site
      login("dick")
      post(:create, params: params)

      assert_flash_error
      assert_redirected_to(project_path(@project.id))
    end

    # What the modal trigger asks for, and what Turbo needs back
    # to put the modal in the page: a response answering as HTML
    # never reaches the DOM.
    def test_the_modals_answer_as_a_turbo_stream
      site = importing_site
      make_admin("dick")

      get(:confirm_on, params: params, format: :turbo_stream)

      assert_response(:success)
      assert_equal("text/vnd.turbo-stream.html", @response.media_type)
      assert_select("#modal_#{Views::Controllers::Projects::AutoImports::
                              ConfirmOn::MODAL_ID}")

      site.update!(auto_import: true)
      get(:confirm_off, params: params, format: :turbo_stream)

      assert_response(:success)
      assert_equal("text/vnd.turbo-stream.html", @response.media_type)
      assert_select("#modal_#{Views::Controllers::Projects::AutoImports::
                              ConfirmOff::MODAL_ID}")
    end
  end
end
