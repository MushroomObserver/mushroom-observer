# frozen_string_literal: true

require("application_system_test_case")

# The switch for unattended iNaturalist importing opens a modal, and
# nothing short of a browser proves it opens: the element id the
# trigger reaches for, the media type Turbo needs back to put the
# modal in the page, and the move into the body all sit between a
# passing controller test and a modal a person can see (#5853).
class ProjectAutoImportModalSystemTest < ApplicationSystemTestCase
  def test_the_switch_opens_the_modal_that_turns_importing_on
    project = project_with_importing_site
    visit(project_external_sites_path(project_id: project.id))

    assert_selector("a[data-modal='modal_project_auto_import_on']")
    click_link(:project_auto_import_turn_on.l)

    assert_selector("#modal_project_auto_import_on", visible: :visible)
    within("#modal_project_auto_import_on") do
      assert_selector(".modal-title",
                      text: :project_auto_import_on_title.l)
      assert_selector("#auto_import_decision")
    end
  end

  def test_the_switch_opens_the_modal_that_turns_importing_off
    project = project_with_importing_site(auto_import: true)
    visit(project_external_sites_path(project_id: project.id))

    assert_selector("a[data-modal='modal_project_auto_import_off']")
    click_link(:project_auto_import_turn_off.l)

    assert_selector("#modal_project_auto_import_off", visible: :visible)
    within("#modal_project_auto_import_off") do
      assert_selector(".modal-title",
                      text: :project_auto_import_off_title.l)
    end
  end

  # The running count changes while the modal is closed, so opening it
  # again has to ask the server rather than show the earlier copy.
  def test_reopening_the_off_modal_shows_the_current_count
    project = project_with_importing_site(auto_import: true)
    import = InatImport.create!(project: project, user: users(:dick),
                                import_others: true, state: "Importing",
                                imported_count: 3)
    visit(project_external_sites_path(project_id: project.id))

    click_link(:project_auto_import_turn_off.l)
    assert_selector("#modal_project_auto_import_off p", text: /\b3\b/)
    within("#modal_project_auto_import_off") { find(".close").click }
    assert_no_selector("#modal_project_auto_import_off", visible: :visible)

    import.update!(imported_count: 5)
    click_link(:project_auto_import_turn_off.l)
    assert_selector("#modal_project_auto_import_off p", text: /\b5\b/)
  end

  private

  # A count that is known and fits is what offers the switch.
  def project_with_importing_site(**args)
    project = projects(:eol_project)
    ProjectExternalSite.create!(
      project: project, external_site: external_sites(:inaturalist),
      remote_project_id: "303327", remote_project_name: "2026 NAMA Yoop",
      importing: true, candidate_count: 16,
      candidate_count_checked_at: Time.zone.now, **args
    )
    project.add_administrator(users(:dick))
    login!(users(:dick))
    project
  end
end
