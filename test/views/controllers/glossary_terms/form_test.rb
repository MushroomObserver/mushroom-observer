# frozen_string_literal: true

require("test_helper")

module Views::Controllers::GlossaryTerms
  class FormTest < ComponentTestCase
    def setup
      super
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

    def test_new_record_has_no_image_management
      assert_includes(@html, :glossary_term_images_none.l)
      assert_no_html(@html, "#glossary_term_images_gallery")
    end

    def test_existing_record_has_image_gallery_and_add_controls
      @glossary_term = glossary_terms(:plane_glossary_term)
      html = render_form

      assert_html(html, "#glossary_term_images_gallery")
      assert_includes(html, :glossary_term_images_heading.l)
      assert_html(html, "a", text: :image_reuse_images.l)
      assert_html(html, "input[type='file'][multiple]")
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

      # Note that the !image! macro isn't usable here
      assert_includes(@html, "attach images below instead")
    end

    private

    def render_form
      render(Form.new(@glossary_term))
    end
  end
end
