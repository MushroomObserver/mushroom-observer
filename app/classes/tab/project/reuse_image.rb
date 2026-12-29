# frozen_string_literal: true

# "Reuse an existing image" link, on the project admin form.
class Tab::Project::ReuseImage < Tab::Base
  def initialize(project:)
    super()
    @project = project
  end

  def title
    :image_attachment_reuse.t
  end

  def alt_title
    "reuse_image"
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
