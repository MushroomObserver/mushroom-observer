# frozen_string_literal: true

# A project admin page's current-image display -- also the
# turbo_stream replace target for Images::UploadsController#create
# and Images::ReuseController#update/#destroy, so TARGET_ID must stay
# in sync with those controllers. Crops the image the same way
# Banner does (Components::BannerImage), so the preview matches what
# the project banner will show.
module Views::Controllers::Projects
  class CurrentImage < Views::Base
    TARGET_ID = "project_current_image"

    prop :target, ::Project

    def view_template
      div(id: TARGET_ID) do
        if @target.image
          render_current_image
        else
          p { :project_current_image_none.l }
        end
      end
    end

    private

    def render_current_image
      BannerImage(image: @target.image) do
        div(class: "top-right m-2") { render_remove_button }
      end
    end

    def render_remove_button
      Button(
        name: :image_remove_remove.l,
        icon: :remove,
        icon_class: "text-danger",
        icon_position: :after,
        show_label: :always,
        size: :sm,
        data: {
          action: "image-attachment#remove",
          image_attachment_url_param: detach_image_path(
            @target.image.id, target_type: "Project", target_id: @target.id
          )
        }
      )
    end
  end
end
