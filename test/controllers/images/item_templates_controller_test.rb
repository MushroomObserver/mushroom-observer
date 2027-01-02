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

    # A reuse pick (one or more existing image_ids) renders the
    # "good" status path -- no upload namespace, no FileReader hook --
    # with a reused marker so the JS can log it as reused, not created.
    def test_new_for_reuse_pick
      login("dick")
      image = images(:in_situ_image)
      get(:new, params: { target_type: "Observation",
                          image_ids: [image.id.to_s] })

      assert_response(:success)
      assert_select(
        "[data-form-images--observation-target='item']" \
        "[data-image-status='good'][data-reused='true']" \
        "[data-image-uuid='#{image.id}']"
      )
      assert_select(
        "[data-form-images--observation-target='thumbnail']" \
        "[data-image-status='good'][data-reused='true']"
      )
    end

    # Single belongs_to :image targets (User/Project) stage a reuse
    # pick in place instead of rendering a carousel append.
    def test_new_for_user_profile_stages_image
      dick = login("dick")
      assert_nil(dick.image_id, "Test needs a user with no image")
      image = images(:in_situ_image)
      get(:new, params: { target_type: "User", target_id: dick.id,
                          image_id: image.id })

      assert_response(:success)
      assert_select(
        "turbo-stream[action='replace'][target='user_image_manager']"
      )
      assert_select("a", text: :image_reset_pick.l, count: 0)
    end

    # A User that already has an image offers Reset once a reuse
    # pick is staged over it, so the pick can be dropped without
    # saving instead of detaching the original image on submit.
    def test_new_for_user_profile_offers_reset_when_image_already_set
      rolf = login("rolf")
      assert_not_nil(rolf.image_id, "Test needs a user with an image")
      other_image = images(:commercial_inquiry_image)
      get(:new, params: { target_type: "User", target_id: rolf.id,
                          image_id: other_image.id })

      assert_response(:success)
      assert_select("a[href=?]", edit_account_profile_path,
                    { text: :image_reset_pick.l },
                    "Reset link should be offered")
    end

    def test_new_for_project_stages_image
      project = projects(:empty_project)
      assert_nil(project.image_id, "Test needs a project with no image")
      image = images(:in_situ_image)
      login("mary")
      get(:new, params: { target_type: "Project", target_id: project.id,
                          image_id: image.id })

      assert_response(:success)
      assert_select(
        "turbo-stream[action='replace'][target='project_image_manager']"
      )
      assert_select("a", text: :image_reset_pick.l, count: 0)
    end

    # A Project that already has an image offers Reset the same way.
    def test_new_for_project_stages_image_offers_reset_when_image_set
      project = projects(:albion_project)
      assert_not_nil(project.image_id, "Test needs a project with an image")
      other_image = images(:commercial_inquiry_image)
      login("dick")
      get(:new, params: { target_type: "Project", target_id: project.id,
                          image_id: other_image.id })

      assert_response(:success)
      assert_select("a[href=?]", project_admin_path(project_id: project.id),
                    { text: :image_reset_pick.l },
                    "Reset link should be offered")
    end

    def test_new_for_single_slot_bad_image_id
      dick = login("dick")
      get(:new, params: { target_type: "User", target_id: dick.id,
                          image_id: "999999" })

      assert_response(:not_found)
    end

    def test_new_for_reuse_pick_multiple
      login("dick")
      image1 = images(:in_situ_image)
      image2 = images(:turned_over_image)
      get(:new, params: { target_type: "GlossaryTerm",
                          image_ids: [image1.id.to_s, image2.id.to_s] })

      assert_response(:success)
      assert_select(
        "[data-form-images--glossary-term-target='item']" \
        "[data-image-uuid='#{image1.id}']"
      )
      assert_select(
        "[data-form-images--glossary-term-target='item']" \
        "[data-image-uuid='#{image2.id}']"
      )
    end
  end
end
