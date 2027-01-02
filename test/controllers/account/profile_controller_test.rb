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

    # A stale/tampered image_id that doesn't resolve to any Image
    # must leave the user's current image alone, not clear it.
    def test_edit_stale_image_id_does_not_clear_current_image
      assert_not_nil(rolf.image_id, "Test needs a user with an image")
      login("rolf")

      get(:edit, params: { image_id: "999999999" })

      assert_response(:success)
      assert_select("input[name='user[image_id]'][value=?]",
                    rolf.image_id.to_s)
      assert_select("a", text: :image_reset_pick.l, count: 0)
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

    # A failed replacement upload must not clear the profile image
    # that's already there -- only an explicitly blank image_id does
    # that.
    def test_update_failed_upload_preserves_existing_image
      assert_not_nil(rolf.image_id, "Test needs a user with an image")
      existing_image_id = rolf.image_id
      login("rolf", "testpassword")
      file = Rack::Test::UploadedFile.new(
        Rails.root.join("test/images/Coprinus_comatus.jpg").to_s,
        "image/jpeg"
      )
      bad_image = images(:peltigera_image)

      bad_image.stub(:save, false) do
        Image.stub(:new, bad_image) do
          patch(:update, params: {
                  user: {
                    name: rolf.name, notes: "", mailing_address: "",
                    place_name: "", image_id: existing_image_id.to_s,
                    image: {
                      file: file, copyright_holder: "Someone Else",
                      "when(1i)" => "2020", "when(2i)" => "1",
                      "when(3i)" => "1", license_id: rolf.license.id.to_s
                    }
                  }
                })
        end
      end

      assert_equal(existing_image_id, rolf.reload.image_id)
    end

    # A staged replacement's Reset link must survive the invalid
    # re-render the same way the initially-staged pick does (see
    # test_edit_offers_reset_when_image_and_pick_staged above) --
    # otherwise the only way to drop the staged pick is to save over
    # the validation error first.
    def test_update_invalid_user_keeps_reset_for_staged_image
      assert_not_nil(rolf.image_id, "Test needs a user with an image")
      other_image = images(:commercial_inquiry_image)
      login("rolf", "testpassword")
      too_long = "x" * 1000

      patch(:update, params: {
              user: {
                name: too_long, notes: "", mailing_address: "",
                place_name: "", image_id: other_image.id.to_s
              }
            })

      assert_unprocessable
      assert_select("a[href=?]", edit_account_profile_path,
                    { text: :image_reset_pick.l },
                    "Reset link should be offered")
    end

    # A reused image's edited copyright metadata must not persist when
    # the rest of the submission fails validation.
    def test_update_invalid_user_does_not_persist_copyright_edit
      image = images(:commercial_inquiry_image)
      assert_equal(rolf, image.user)
      original_holder = image.copyright_holder
      login("rolf", "testpassword")
      too_long = "x" * 1000

      patch(:update, params: {
              user: {
                name: too_long, notes: "", mailing_address: "",
                place_name: "", image_id: image.id.to_s,
                image: {
                  copyright_holder: "Edited Holder",
                  "when(1i)" => image.when.year.to_s,
                  "when(2i)" => image.when.month.to_s,
                  "when(3i)" => image.when.day.to_s,
                  license_id: image.license_id.to_s, notes: image.notes.to_s
                }
              }
            })

      assert_unprocessable
      assert_equal(original_holder, image.reload.copyright_holder)
    end

    # The "no changes" branch doesn't call @user.save -- a reused
    # image's metadata edit still has to persist there, since nothing
    # about this submission failed. image_id echoes rolf's current
    # image back (same as test_no_changes_flash), so @user has no
    # changes -- only the image's copyright fields do.
    def test_update_no_user_changes_still_persists_copyright_edit
      image = rolf.image
      assert_not_nil(image, "Test needs a user with an image")
      login("rolf", "testpassword")

      patch(:update, params: {
              user: {
                name: rolf.name, notes: "", mailing_address: "",
                place_name: "", image_id: image.id.to_s,
                image: {
                  copyright_holder: "Edited Holder",
                  "when(1i)" => image.when.year.to_s,
                  "when(2i)" => image.when.month.to_s,
                  "when(3i)" => image.when.day.to_s,
                  license_id: image.license_id.to_s, notes: image.notes.to_s
                }
              }
            })

      assert_flash(:runtime_no_changes)
      assert_equal("Edited Holder", image.reload.copyright_holder)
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
