# frozen_string_literal: true

# "Reuse an existing image" link, on the project admin form.
class Tab::Project::ReuseImage < Tab::Base
  def initialize(project:)
    super()
    @project = project
  end

  def title
    :form_projects_image_reuse.t
  end

  def path
    images_reuse_path(target_type: "Project", target_id: @project.id)
  end

  def html_options
    { icon: :reuse }
  end

  def model
    @project
  end
end
