# frozen_string_literal: true

# Full-width, fixed-height, cropped banner image, used by
# Views::Controllers::Projects::Banner. Crops via object-fit: cover,
# see mo/_images.scss and _utilities.scss. Yields for overlay
# content positioned via .position-relative.
class Components::BannerImage < Components::Base
  prop :image, ::Image
  prop :attributes, _Hash(Symbol, _Any?), :**

  def view_template
    div(**mix({ class: "banner-image-wrap position-relative" },
              @attributes)) do
      img(src: @image.large_url, class: "object-fit-cover")
      yield if block_given?
    end
  end
end
