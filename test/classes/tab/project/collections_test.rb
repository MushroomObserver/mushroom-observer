# frozen_string_literal: true

require("test_helper")

# Tests for Tab::Project::Banner + AdminSubtabs. Banner's `#tabs`
# order MUST match the pre-conversion view exactly — this is what
# the user sees in the tab strip on every project page. Each
# conditional branch (observations.any? / species_lists.any? /
# is_admin? / has_targets?) is exercised with the order pinned via
# `assert_equal(expected_order, actual.map(&:class))`.
module Tab::Project
  class CollectionsTest < UnitTestCase
    # Bolete project: has observations, has species_lists, dick is
    # admin, mary is a member (not admin). No targets set.
    def test_banner_with_observations_admin_user
      bolete = projects(:bolete_project)
      dick = users(:dick)

      tabs = Tab::Project::Banner.new(project: bolete, user: dick).to_a

      assert_equal(
        [Tab::Project::Summary,
         Tab::Project::Observations,
         Tab::Project::SpeciesLists,
         Tab::Project::Names,
         Tab::Project::Locations,
         Tab::Project::Participants,
         Tab::Project::Analytics,
         Tab::Project::Admin],
        tabs.map(&:class)
      )
    end

    def test_banner_with_observations_non_admin_member
      bolete = projects(:bolete_project)
      mary = users(:mary)

      tabs = Tab::Project::Banner.new(project: bolete, user: mary).to_a

      # mary is a member but NOT an admin → no Admin tab, no Updates
      assert_equal(
        [Tab::Project::Summary,
         Tab::Project::Observations,
         Tab::Project::SpeciesLists,
         Tab::Project::Names,
         Tab::Project::Locations,
         Tab::Project::Analytics],
        tabs.map(&:class)
      )
    end

    def test_banner_with_observations_anonymous_user
      bolete = projects(:bolete_project)

      tabs = Tab::Project::Banner.new(project: bolete, user: nil).to_a

      # Anonymous → no Admin, no Updates
      assert_equal(
        [Tab::Project::Summary,
         Tab::Project::Observations,
         Tab::Project::SpeciesLists,
         Tab::Project::Names,
         Tab::Project::Locations,
         Tab::Project::Analytics],
        tabs.map(&:class)
      )
    end

    # empty_project: no observations, no species_lists. mary is admin.
    def test_banner_no_observations_no_species_lists_admin_user
      empty = projects(:empty_project)
      mary = users(:mary)

      tabs = Tab::Project::Banner.new(project: empty, user: mary).to_a

      # Non-observation branch + no species_lists → SpeciesLists omitted.
      # mary is admin → Admin appears. No targets → no Updates.
      assert_equal(
        [Tab::Project::Summary,
         Tab::Project::Names,
         Tab::Project::Locations,
         Tab::Project::Admin],
        tabs.map(&:class)
      )
    end

    # two_list_project: no observations, has species_lists. mary is admin.
    def test_banner_no_observations_with_species_lists
      two_list = projects(:two_list_project)
      mary = users(:mary)

      tabs = Tab::Project::Banner.new(project: two_list, user: mary).to_a

      # Non-observation branch + species_lists.any? → SpeciesLists
      # appears between Summary and Names.
      assert_equal(
        [Tab::Project::Summary,
         Tab::Project::SpeciesLists,
         Tab::Project::Names,
         Tab::Project::Locations,
         Tab::Project::Admin],
        tabs.map(&:class)
      )
    end

    def test_banner_enumerable_yields_tab_pororos
      bolete = projects(:bolete_project)
      collection = Tab::Project::Banner.new(project: bolete, user: nil)
      collected = collection.map(&:class)

      assert_equal(collection.to_a.map(&:class), collected)
      collection.each { |t| assert_kind_of(Tab::Base, t) }
    end

    # AdminSubtabs: Details, Members, Aliases, Field Slips, External
    # Sites. Anyone reading the strip is a project admin, and the last
    # of those is theirs as of #5853.
    def test_admin_subtabs_order
      bolete = projects(:bolete_project)
      tabs = Tab::Project::AdminSubtabs.new(project: bolete).to_a

      assert_equal(
        [Tab::Project::AdminDetails,
         Tab::Project::AdminMembers,
         Tab::Project::AdminAliases,
         Tab::Project::AdminFieldSlips,
         Tab::Project::AdminExternalSites],
        tabs.map(&:class)
      )
    end

    def test_admin_external_sites_tab
      bolete = projects(:bolete_project)
      tab = Tab::Project::AdminExternalSites.new(project: bolete)

      assert_equal(:project_sites_tab.l, tab.title)
      assert_equal(routes.project_external_sites_path(project_id: bolete.id),
                   tab.path)
      assert_equal("external_sites", tab.alt_title)
      assert_equal("external_sites", tab.nav_key)
    end

    def test_admin_field_slips_tab
      bolete = projects(:bolete_project)
      tab = Tab::Project::AdminFieldSlips.new(project: bolete)

      assert_equal("#{bolete.field_slips.count} #{:field_slips.ti}", tab.title)
      assert_equal(routes.field_slips_path(project: bolete.id), tab.path)
      assert_equal("field_slips", tab.alt_title)
      assert_equal("field_slips", tab.nav_key)
    end

    # ObservationSubtabs: Observations, Map, Images, Download, plus
    # Field Slips when the project has a field_slip_prefix.
    def test_observation_subtabs_order
      bolete = projects(:bolete_project) # field_slip_prefix: "BLT"
      tabs = Tab::Project::ObservationSubtabs.new(
        project: bolete, query: nil, controller: stub_controller
      ).to_a

      assert_equal(
        [Tab::Project::ObservationIndex,
         Tab::Project::ObservationMap,
         Tab::Project::ObservationImages,
         Tab::Project::ObservationDownload,
         Tab::Project::ObservationFieldSlips],
        tabs.map(&:class)
      )
    end

    # Slip Review is for the admins of a Project with field slips.
    def test_observation_subtabs_slip_review_for_admins
      bolete = projects(:bolete_project) # field_slip_prefix: "BLT"
      tabs = lambda do |user|
        Tab::Project::ObservationSubtabs.new(
          project: bolete, query: nil, controller: stub_controller, user: user
        ).to_a.map(&:class)
      end

      assert_equal(Tab::Project::ObservationSlipReview,
                   tabs.call(users(:dick)).last)
      assert_not_includes(tabs.call(users(:mary)),
                          Tab::Project::ObservationSlipReview)
      tab = Tab::Project::ObservationSlipReview.new(project: bolete)
      assert_equal(:field_slip_review_tab.l, tab.title)
      assert_equal(routes.project_field_slip_review_items_path(bolete.id),
                   tab.path)
      assert_equal("slip_review", tab.nav_key)
    end

    def test_observation_subtabs_without_field_slip_prefix
      empty = projects(:empty_project) # no field_slip_prefix
      tabs = Tab::Project::ObservationSubtabs.new(
        project: empty, query: nil, controller: stub_controller
      ).to_a

      assert_equal(
        [Tab::Project::ObservationIndex,
         Tab::Project::ObservationMap,
         Tab::Project::ObservationImages,
         Tab::Project::ObservationDownload],
        tabs.map(&:class)
      )
    end

    def test_observation_subtabs_with_constraints
      rare_fungi = projects(:rare_fungi_project) # has targets, no fs prefix
      tabs = Tab::Project::ObservationSubtabs.new(
        project: rare_fungi, query: nil, controller: stub_controller
      ).to_a

      assert_equal(
        [Tab::Project::ObservationIndex,
         Tab::Project::ObservationMap,
         Tab::Project::ObservationImages,
         Tab::Project::ObservationDownload,
         Tab::Project::ObservationViolations],
        tabs.map(&:class)
      )
    end

    # IndexNav: the "Add Project" action-nav collection for the
    # projects index page.
    def test_index_nav_collection
      tabs = Tab::Project::IndexNav.new.to_a

      assert_equal([Tab::Project::New], tabs.map(&:class))
    end

    # FormNew: just a cancel-to-index link.
    def test_form_new_collection
      tabs = Tab::Project::FormNew.new.to_a

      assert_equal([Tab::Project::Index], tabs.map(&:class))
    end

    # Members::FormNew: a single "cancel and show project" link.
    def test_members_form_new_collection
      project = projects(:bolete_project)
      tabs = Tab::Project::Members::FormNew.new(project: project).to_a

      assert_equal([Tab::Object::Return], tabs.map(&:class))
    end

    # Members::FormEdit with permission: cancel-to-index +
    # cancel-and-show + edit-project-link.
    def test_members_form_edit_collection_with_permission
      project = projects(:bolete_project)
      tabs = Tab::Project::Members::FormEdit.new(
        project: project, permission: true
      ).to_a

      assert_equal(
        [Tab::Project::Index,
         Tab::Object::Return,
         Tab::Project::ChangeMemberStatus],
        tabs.map(&:class)
      )
    end

    # Members::FormEdit without permission: empty (the controller
    # gates access upstream; this is defensive — preserves the
    # pre-conversion helper's `return unless permission?` behavior).
    def test_members_form_edit_collection_without_permission_is_empty
      project = projects(:bolete_project)
      tabs = Tab::Project::Members::FormEdit.new(
        project: project, permission: false
      ).to_a

      assert_empty(tabs)
    end

    private

    def routes
      Rails.application.routes.url_helpers
    end

    # ObservationSubtabs calls `controller.q_param(query)` to build
    # its Map/Download tabs' q param -- a minimal stand-in, since
    # these tests only assert tab order/class, not a built path.
    def stub_controller
      Object.new.tap { |o| o.define_singleton_method(:q_param) { |*| nil } }
    end
  end
end
