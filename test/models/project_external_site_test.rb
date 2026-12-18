# frozen_string_literal: true

require("test_helper")

# A project's relationship with one external site: where its
# observations may come from there, and what MO may do about them
# (#5416).
class ProjectExternalSiteTest < UnitTestCase
  def setup
    super
    @project = projects(:eol_project)
    @site = external_sites(:inaturalist)
  end

  def new_site(**args)
    ProjectExternalSite.new(project: @project, external_site: @site, **args)
  end

  def test_a_row_needs_neither_shape_nor_action
    assert(new_site.save)
  end

  def test_one_row_per_site_per_project
    new_site(remote_project_id: "169620").save!
    duplicate = new_site(remote_project_id: "169621")

    assert_not(duplicate.valid?)
    assert(duplicate.errors[:external_site_id].any?)
  end

  # A row just saved with no count yet is waiting on the count its
  # save queued; one answered, or saved a while ago, is not.
  def test_a_count_is_pending_just_after_a_save
    row = new_site(remote_project_id: "169620")
    assert_not(row.candidate_count_pending?, "An unsaved row has no job")

    row.save!
    assert(row.candidate_count_pending?)

    row.record_candidate_count(12)
    assert_not(row.candidate_count_pending?)

    row.update_columns(candidate_count: nil, candidate_count_checked_at: nil,
                       updated_at: 2.minutes.ago)
    assert_not(row.candidate_count_pending?,
               "A count that did not land stops being pending")
  end

  def test_same_site_for_another_project
    new_site(remote_project_id: "169620").save!
    other = ProjectExternalSite.new(project: projects(:bolete_project),
                                    external_site: @site,
                                    remote_project_id: "169620")

    assert(other.valid?)
  end

  # A sister collection to mirror, or constraints of the project's to
  # search by (#5853).
  def test_configured_by_either_shape
    assert_not(new_site.configured?)
    assert(new_site(remote_project_id: "169620").configured?)

    @project.project_target_names.create!(name: names(:fungi))
    # target_names_present? memoizes, and reload leaves an ivar alone
    @project = Project.find(@project.id)

    assert(new_site.configured?,
           "a project with constraints has something to search by")
  end

  def test_importing_needs_a_source
    site = new_site(importing: true)

    assert_not(site.valid?)
    assert(site.errors[:base].any?)
  end

  def test_a_configured_row_may_act
    site = new_site(importing: true, remote_project_id: "169620")

    assert(site.valid?)
    assert(site.acting?)
  end

  # Alerting belongs to the project (#5721), so a row that imports
  # nothing still acts when one of the project's admins subscribed.
  def test_a_row_of_an_alerting_project_acts
    project = projects(:rare_fungi_project)
    project.alerts_for(users(:mary), true)
    site = ProjectExternalSite.new(project: project, external_site: @site)

    assert(site.acting?)
  end

  def test_remote_url_points_at_the_project_on_the_site
    assert_nil(new_site.remote_url)
    assert_equal("#{Inat::Constants::SITE}/projects/169620",
                 new_site(remote_project_id: "169620").remote_url)
  end

  def test_scopes
    importing = new_site(importing: true, remote_project_id: "169620")
    importing.save!
    idle = ProjectExternalSite.create!(project: projects(:bolete_project),
                                       external_site: @site)

    assert_includes(ProjectExternalSite.importing, importing)
    assert_not_includes(ProjectExternalSite.importing, idle)
    assert_equal([importing], ProjectExternalSite.acting.to_a)
    assert_empty(ProjectExternalSite.auto_importing,
                 "A row that may import does not import " \
                 "unattended until someone says so")

    importing.update!(auto_import: true)

    assert_equal([importing], ProjectExternalSite.auto_importing.to_a)

    alerting = ProjectExternalSite.create!(
      project: projects(:rare_fungi_project), external_site: @site
    )
    projects(:rare_fungi_project).alerts_for(users(:mary), true)

    assert_equal([importing, alerting].sort_by(&:id),
                 ProjectExternalSite.acting.order(:id).to_a)
  end

  # Ticking the box is where a project mirroring something the size
  # of an order is told no, rather than part way through an import.
  def test_a_total_over_the_cap_refuses_to_turn_importing_on
    site = new_site(remote_project_id: "303327",
                    candidate_count: Inat::Constants::IMPORT_CAP + 1,
                    candidate_count_checked_at: Time.zone.now)
    site.save!
    site.importing = true

    assert_not(site.valid?)
    assert(site.errors.of_kind?(:base, :project_site_over_import_cap),
           "The cap refusal should name the cap")
  end

  def test_a_total_under_the_cap_turns_importing_on
    site = new_site(remote_project_id: "303327",
                    candidate_count: 1,
                    candidate_count_checked_at: Time.zone.now)
    site.save!
    site.importing = true

    assert(site.valid?)
  end

  def test_project_destroy_takes_its_rows
    site = new_site
    site.save!

    @project.destroy

    assert_not(ProjectExternalSite.exists?(site.id))
  end
end
