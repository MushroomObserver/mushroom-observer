# frozen_string_literal: true

module Views::Controllers::GlossaryTerms::Images
  # Grid of a glossary term's attached images, rendered inside the
  # term's Edit form. Also the turbo_stream replace target for
  # Images::UploadsController#create and Images::ReuseController#
  # update/#destroy, so the DOM id (GALLERY_ID) must stay in sync with
  # those controllers.
  class Gallery < Views::Base
    GALLERY_ID = "glossary_term_images_gallery"

    prop :term, ::GlossaryTerm

    def view_template
      div(id: GALLERY_ID) do
        if @term.images.empty?
          p { :glossary_term_images_gallery_empty.l }
        else
          Grid() { @term.images.each { |image| render_image_cell(image) } }
        end
      end
    end

    private

    def render_image_cell(image)
      render(Components::Grid::Box.new(id: image.id)) do
        Panel do |panel|
          panel.with_thumbnail { render_image_preview(image) }
          panel.with_body(classes: "pt-1 text-center") do
            render(::Components::Image::OriginalFilenameRow.new(image: image))
            div(class: "mt-2 d-flex justify-content-between " \
                       "align-items-center") do
              render_thumb_radio(image)
              render_remove_button(image)
            end
          end
        end
      end
    end

    def render_image_preview(image)
      InteractiveImage(
        user: current_user, image: image,
        show_filename_row: false, votes: false
      )
    end

    def render_thumb_radio(image)
      render(Components::ApplicationForm::ButtonStyleRadio.new(
               name: "glossary_term[thumb_image_id]", value: image.id,
               id: "thumb_image_id_#{image.id}",
               checked: @term.thumb_image_id == image.id,
               size: :sm, label: { class: "thumb_img_btn mr-2" }
             )) do
        span(class: "set_thumb_img_text") { :glossary_term_images_set_first.l }
        span(class: "is_thumb_img_text") { :glossary_term_images_first.l }
      end
    end

    def render_remove_button(image)
      Button(
        size: :sm,
        name: :image_remove_remove.l,
        icon: :remove,
        icon_class: "text-danger",
        icon_position: :after,
        show_label: :always,
        data: {
          action: "image-attachment#remove",
          image_attachment_url_param: detach_image_path(
            image.id, target_type: "GlossaryTerm", target_id: @term.id
          )
        }
      )
    end
  end
end
