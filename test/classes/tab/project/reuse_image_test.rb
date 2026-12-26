# frozen_string_literal: true

require("test_helper")

class Tab::Project::ReuseImageTest < UnitTestCase
  def routes
    Rails.application.routes.url_helpers
  end

  def test_reuse_image
    project = projects(:eol_project)
    tab = Tab::Project::ReuseImage.new(project: project)

    assert_equal(:form_projects_image_reuse.t, tab.title)
    assert_equal(
      routes.images_reuse_path(target_type: "Project",
                               target_id: project.id),
      tab.path
    )
    assert_equal(
      { icon: :reuse,
        class: "reuse_an_existing_image_project_link " \
               "reuse_an_existing_image_project_link_#{project.id}" },
      tab.html_options
    )
    assert_equal(project, tab.model)
  end
end
