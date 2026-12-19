# frozen_string_literal: true

require("test_helper")

module Views::Controllers::GlossaryTerms::Images
  class GalleryTest < ComponentTestCase
    def test_renders_a_card_per_image_with_thumb_radio_and_remove_button
      term = glossary_terms(:plane_glossary_term)
      html = render_gallery(term)

      assert_html(html, "#glossary_term_images_gallery")
      term.images.each do |image|
        assert_html(
          html,
          "input[type='radio'][name='glossary_term[thumb_image_id]']" \
          "[value='#{image.id}']"
        )
        assert_html(
          html,
          "[data-action='image-attachment#remove']" \
          "[data-image-attachment-url-param=" \
          "'#{routes.detach_image_path(image.id, target_type: "GlossaryTerm",
                                                 target_id: term.id)}']"
        )
      end
      assert_html(
        html,
        "input[type='radio'][value='#{term.thumb_image_id}'][checked]"
      )
    end

    def test_renders_a_message_when_no_images_attached
      term = glossary_terms(:no_images_glossary_term)
      html = render_gallery(term)

      assert_html(html, "#glossary_term_images_gallery")
      assert_no_html(html, "input[type='radio']")
      assert_includes(html, :glossary_term_images_gallery_empty.l)
    end

    private

    def render_gallery(term)
      render(Gallery.new(term: term))
    end
  end
end
