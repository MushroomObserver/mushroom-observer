# frozen_string_literal: true

# The profile edit page's current-image display -- also the
# turbo_stream replace target for Images::UploadsController#create
# and Images::ReuseController#update/#destroy, so TARGET_ID must stay
# in sync with those controllers.
module Views::Controllers::Account::Profile
  class CurrentImage < Views::Base
    TARGET_ID = "profile_current_image"

    prop :target, ::User

    def view_template
      div(id: TARGET_ID) do
        render_current_image if @target.image
      end
    end

    private

    def render_current_image
      div(class: "position-relative d-inline-block mb-3") do
        InteractiveImage(user: @target, image: @target.image, votes: false)
        div(class: "top-right p-card") { render_remove_button }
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
            @target.image.id, target_type: "User", target_id: @target.id
          )
        }
      )
    end
  end
end
