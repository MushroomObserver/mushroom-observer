# frozen_string_literal: true

require("test_helper")

# tests of Profile controller
module Account
  class ProfileControllerTest < FunctionalTestCase
    def test_edit
      # First make sure it can serve the form to start with.
      requires_login("edit")
      # Drag/drop/paste work on the whole page, not just the image
      # column -- the controller sits on the row wrapping both.
      assert_select("[data-controller~='image-attachment']")

      # Now change everything. (Note this user owns no images, so this tests
      # the bulk copyright_holder updater in the boundary case of no images.)
      params = {
        user: {
          name: "new_name",
          notes: "new_notes",
          place_name: "Burbank, California, USA",
          mailing_address: ""
        }
      }
      patch(:update, params: params)
      assert_flash(:runtime_profile_success)

      # Make sure changes were made.
      user = rolf.reload
      assert_equal("new_name", user.name)
      assert_equal("new_notes", user.notes)
      assert_equal(locations(:burbank), user.location)
    end

    # A profile with no attached image has nothing to reset a staged
    # reuse pick back to, so Reset stays hidden even with a pick
    # staged.
    def test_edit_hides_reset_when_no_image_and_pick_staged
      mary = users(:mary)
      assert_nil(mary.image_id, "Test needs a user with no image")
      other_image = images(:commercial_inquiry_image)
      login("mary")

      get(:edit, params: { image_id: other_image.id.to_s })

      assert_response(:success)
      assert_select("a", text: :image_reset_pick.l, count: 0)
    end

    # A profile that already has an image offers Reset once a reuse
    # pick is staged over it, so the pick can be dropped without
    # saving.
    def test_edit_offers_reset_when_image_and_pick_staged
      assert_not_nil(rolf.image_id, "Test needs a user with an image")
      other_image = images(:commercial_inquiry_image)
      login("rolf")

      get(:edit, params: { image_id: other_image.id.to_s })

      assert_response(:success)
      assert_select("a[href=?]", edit_account_profile_path,
                    { text: :image_reset_pick.l },
                    "Reset link should be offered")
    end

    # Without a linked iNat account, the Danger Zone offers to link one.
    def test_danger_zone_without_inat_account
      rolf.update!(inat_username: nil)
      login("rolf")

      get(:edit)

      assert_select("#profile_danger_zone " \
                    "a[href='#{new_account_inat_link_path}']")
      assert_select("#inat_opt_out_form", count: 0)
      assert_select("#profile_danger_zone " \
                    "a[href='#{new_account_content_purge_path}']")
    end

    def test_danger_zone_with_inat_account_and_purge_running
      rolf.update!(inat_username: "rolf_on_inat", inat_import_opt_out: true)
      ContentPurge.create!(user: rolf, target_user: rolf, image_count: 9,
                           deleted_image_count: 4)
      login("rolf")

      get(:edit)

      assert_select("form#inat_opt_out_form" \
                    "[action='#{account_inat_opt_out_path}'] " \
                    "input[name='user[inat_import_opt_out]'][checked]")
      assert_select("#profile_content_purge_status",
                    text: :profile_content_purge_running.l(deleted: 4,
                                                           count: 9))
      assert_select("a[href='#{new_account_content_purge_path}']", count: 0)
    end

    # Submitting with no meaningful changes shows "no changes" flash.
    # Guards against nil text fields (notes, mailing_address) being submitted
    # as "" and triggering a false dirty-record detection via nil != "".
    def test_no_changes_flash
      login("rolf", "testpassword")

      # rolf has nil notes and nil mailing_address in fixtures —
      # the exact case the bug was: nil != "" tripped @user.changed?.
      # image_id echoes rolf's current image back, as the edit form's
      # hidden field would -- omitting it reads as "remove the image"
      # and would trip @user.changed? too.
      patch(:update, params: {
              user: {
                name: rolf.name,
                notes: "",
                mailing_address: "",
                place_name: "",
                image_id: rolf.image_id.to_s
              }
            })

      assert_flash(:runtime_no_changes)
    end

    # place_name doesn't match any Location → @need_location = true →
    # post-save redirect goes to new_location_path so the user can
    # define it (lines 53, 90-91 of profile_controller.rb). Also bumps
    # `notes` so `@user.changed?` is true and the no-changes early
    # return doesn't fire first.
    def test_update_with_unknown_place_name_redirects_to_new_location
      login("rolf", "testpassword")
      unknown = "Atlantis, Wonderland"

      patch(:update, params: {
              user: {
                name: rolf.name, notes: "fresh notes",
                mailing_address: "", place_name: unknown
              }
            })

      assert_flash(:runtime_profile_must_define)
      assert_redirected_to(new_location_path(where: unknown,
                                             set_user: rolf.id,
                                             format: :html))
    end

    # Blank place_name when the user previously had a location →
    # `@user.location = nil` (line 59 of profile_controller.rb).
    def test_update_with_blank_place_name_clears_location
      rolf.location = locations(:burbank)
      rolf.save!
      assert_not_nil(rolf.reload.location)
      login("rolf", "testpassword")

      patch(:update, params: {
              user: {
                name: rolf.name, notes: "", mailing_address: "",
                place_name: ""
              }
            })

      assert_nil(rolf.reload.location)
    end

    # User save failure → `flash_object_errors` + `render_edit_phlex`
    # (lines 81-82 of profile_controller.rb).
    def test_update_with_invalid_user_renders_edit_form
      login("rolf", "testpassword")
      # Set up a name long enough to trip the User#name length cap.
      too_long = "x" * 1000

      patch(:update, params: {
              user: {
                name: too_long, notes: "", mailing_address: "",
                place_name: ""
              }
            })

      assert_unprocessable
      assert_select("form")
      assert_select("form[data-turbo='true']")
      assert_flash_error
    end
  end
end
