# frozen_string_literal: true

# Full-width, fixed-height, cropped banner image -- shared by
# Views::Controllers::Projects::Banner and the Project current-image
# partial, so both crop a banner photo the same way (`object-fit:
# cover`; see `.banner-image-wrap`/`.object-fit-cover` in
# app/assets/stylesheets/mo/_images.scss and _utilities.scss). Yields
# for overlay content (a title, a remove button, ...) positioned over
# the image via `.position-relative`.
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
