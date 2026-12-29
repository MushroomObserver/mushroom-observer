# frozen_string_literal: true

# "Reuse Images" action link on the glossary term edit form.
class Tab::GlossaryTerm::ReuseImages < Tab::Base
  def initialize(term:)
    super()
    @term = term
  end

  def title
    :image_attachment_reuse.t
  end

  def alt_title
    "reuse_images"
  end

  def path
    images_reuse_path(target_type: "GlossaryTerm", target_id: @term.id)
  end

  def html_options
    { icon: :reuse }
  end

  def model
    @term
  end
end
