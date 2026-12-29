# frozen_string_literal: true

# "Reuse an existing image" link, shared by every form that attaches
# an image to a target (Project banner, Profile picture, GlossaryTerm
# images, Observation images).
class Tab::Image::Reuse < Tab::Base
  def initialize(target:)
    super()
    @target = target
  end

  def title
    :image_attachment_reuse.l
  end

  def path
    images_reuse_path(target_type: @target.class.name, target_id: @target.id)
  end

  def html_options
    { icon: :reuse }
  end

  def model
    @target
  end
end
