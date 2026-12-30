# frozen_string_literal: true

require("test_helper")

module Views::Controllers::GlossaryTerms
  class FormTest < ComponentTestCase
    def setup
      super
      @user = users(:rolf)
      @glossary_term = GlossaryTerm.new
      @html = render_form
    end

    def test_renders_form_with_name_field
      assert_html(@html, "label[for='glossary_term_name']",
                  text: :glossary_term_name.l)
      assert_html(@html,
                  "input[name='glossary_term[name]'][data-autofocus]")
    end

    def test_renders_form_with_description_field
      assert_html(@html, "label[for='glossary_term_description']",
                  text: :glossary_term_description.l)
      assert_html(@html,
                  "textarea[name='glossary_term[description]'][rows='16']")
    end

    def test_renders_submit_button
      assert_html(@html, "button[type='submit']", text: :save.ti)
    end

    # A new term has no id yet to attach against, so uploaded images
    # stay pending (good_image_ids) until the form itself submits --
    # the Reuse modal still opens (nothing attaches until Save), with
    # no target_id in its fetch URL.
    def test_new_record_has_upload_carousel_and_reuse_modal_trigger
      assert_html(@html, "input[type='file']")
      assert_html(@html, "input[type='file'][capture='environment']")
      assert_html(@html,
                  "input[type='hidden'][name='glossary_term[good_image_ids]']")
      assert_html(
        @html,
        "input[type='hidden'][name='glossary_term[reused_image_ids]']"
      )
      assert_html(@html, "a", text: :image_attachment_reuse.l)
      assert_html(
        @html,
        "a[data-action='modal-toggle#showModal:prevent']" \
        "[data-modal-toggle-always-fresh-value]" \
        "[href$='target_type=GlossaryTerm']"
      )
      assert_html(@html, ".panel-heading", text: :images.ti)
      assert_html(@html, ".drop-paste-hint")
    end

    # A persisted term's images render in the same carousel as any
    # newly selected ones (GlossaryTermsController#edit pre-fills
    # good_images with them), each with a thumb radio and a remove
    # button that defers to Save, converged with Observation's form.
    def test_existing_record_has_images_in_carousel_and_add_controls
      @glossary_term = glossary_terms(:plane_glossary_term)
      images = @glossary_term.images_sorted
      html = render_form(good_images: images)

      assert_html(html, ".carousel-item", count: images.size)
      images.each do |image|
        assert_html(
          html,
          "input[type='radio'][name='glossary_term[thumb_image_id]']" \
          "[value='#{image.id}']"
        )
        assert_html(
          html,
          "[data-action='form-images--glossary-term#removeAttachedItem" \
          ":prevent']"
        )
      end
      assert_html(html, "a", text: :image_attachment_reuse.l)
      assert_html(html, "input[type='file']")
    end

    def test_form_has_correct_attributes_for_new_record
      assert_html(@html, "form[action='/glossary_terms']")
      assert_html(@html, "form[method='post']")
    end

    def test_form_has_correct_attributes_for_existing_record
      @glossary_term = glossary_terms(:conic_glossary_term)
      html = render_form

      assert_html(html,
                  "form[action='/glossary_terms/#{@glossary_term.id}']")
      assert_html(html, "input[name='_method']")
      assert_html(html, "input[value='patch']")
    end

    def test_renders_help_text_in_append_slots
      # Name field help text
      assert_includes(@html, "A mycology-specific term")
      assert_includes(@html, "all lower-case except if capitalized")

      # Description field help text
      assert_includes(@html, "A concise definition matching the part of speech")
      assert_includes(@html, "without repeating another")

      # Textile link (contains HTML)
      assert_includes(@html, "This field can be formatted with")
      assert_includes(@html, "Textile</a>")

      # Glossary documentation link (appears in both fields)
      assert_includes(@html, "Documentation and Guidelines")
      assert_includes(
        @html,
        "https://github.com/MushroomObserver/mushroom-observer/blob/main/doc/glossary.md"
      )
    end

    private

    def render_form(good_images: [])
      render(Form.new(@glossary_term, user: @user, good_images: good_images))
    end
  end
end
