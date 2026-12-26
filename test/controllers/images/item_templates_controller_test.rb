# frozen_string_literal: true

require("test_helper")

module Images
  class ItemTemplatesControllerTest < FunctionalTestCase
    def test_new_no_login
      get(:new, params: { target_type: "Observation" })
      assert_response(:redirect)
    end

    def test_new_for_observation
      login("dick")
      get(:new, params: { target_type: "Observation", img_id: "abc123",
                          file_name: "slug.jpg", file_size: "12kb" })

      assert_response(:success)
      assert_select("[data-form-images--observation-target='item']")
      assert_select("[data-form-images--exif-target='item']")
      assert_select("[data-form-images--observation-target='thumbnail']")
    end

    # GlossaryTerm's slide has no EXIF wiring.
    def test_new_for_glossary_term
      login("dick")
      get(:new, params: { target_type: "GlossaryTerm", img_id: "abc123",
                          file_name: "slug.jpg", file_size: "12kb" })

      assert_response(:success)
      assert_select("[data-form-images--glossary-term-target='item']")
      assert_select("[data-form-images--exif-target='item']", count: 0)
      assert_select("[data-form-images--glossary-term-target='thumbnail']")
    end

    # An unrecognized target_type falls back to Observation's config.
    def test_new_for_unknown_target_type
      login("dick")
      get(:new, params: { target_type: "Bogus", img_id: "abc123",
                          file_name: "slug.jpg", file_size: "12kb" })

      assert_response(:success)
      assert_select("[data-form-images--observation-target='item']")
    end
  end
end
