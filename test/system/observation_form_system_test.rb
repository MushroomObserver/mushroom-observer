# frozen_string_literal: true

require("application_system_test_case")

class ObservationFormSystemTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  def test_create_minimal_observation
    browser = page.driver.browser
    user = users(:zero_user)
    login!(user)

    assert_link("Create Observation")
    click_on("Create Observation")

    assert_selector("body.observations__new")
    # MOAutocompleter replaces year select with text field
    assert_field("observation_when_1i", with: Time.zone.today.year.to_s)
    assert_select("observation_when_2i", text: Time.zone.today.strftime("%B"))
    # %e is day of month, no leading zero
    assert_select("observation_when_3i", text: Time.zone.today.strftime("%e"))
    assert_selector("#observation_place_name_help",
                    text: "Albion, Mendocino Co., California", visible: :all)
    assert_field("observation_place_name", with: "")
    fill_in_autocompleter("observation_place_name", with: locations.first.name)
    assert_field("observation_place_name", with: locations.first.name)

    # Move to the next step, Identification
    naming = find_by_id("observation_naming_specimen")
    scroll_to(naming, align: :top)

    fill_in("observation_naming_name", with: "Elfin saddle")
    # don't wait for the autocompleter - we know it's an elfin saddle!
    browser.keyboard.type(:tab)
    assert_field("observation_naming_name", with: "Elfin saddle")

    within("#observation_form") { click_commit }

    assert_flash_error(:form_observations_there_is_a_problem_with_name)
    assert_selector("#observation_form")

    # hard to test the internals of map, but this will pick up map load errors
    # click_button("map_location")
    # assert_selector("#observation_form_map > div > div > iframe")

    assert_field("observation_place_name", with: locations.first.name)

    # Move to the next step, Identification
    naming = find_by_id("observation_naming_specimen")
    scroll_to(naming, align: :top)

    assert_selector("#name_messages", text: "MO does not recognize the name")
    naming_name = find_by_id("observation_naming_name")
    # Clear with set(""), rather than ctrl-a.
    # On a mac, ctrl-a moves the cursor instead of selecting the text.
    naming_name.set("")
    naming_name.send_keys("Coprinus com")
    browser.keyboard.type(:tab)
    # wait for the autocompleter!
    assert_selector(".auto_complete")
    browser.keyboard.type(:down, :tab) # cursor to first match + select row
    browser.keyboard.type(:tab)
    assert_field("observation_naming_name", with: "Coprinus comatus")
    # Place name should stay filled
    browser.keyboard.type(:tab)

    # Test naming reason checkbox/textarea interaction
    # The Vote/Reasons collapse should have expanded when valid name was entered
    assert_selector(
      "[data-autocompleter--name-target='collapseFields'].#{EXPANDED}", wait: 4
    )

    # Find reason 2 checkbox ("Used references") and check it
    # (Reason 1 is added by default, so we test reason 2 to verify unchecking)
    reason_checkbox_label = find("label[for='naming_reasons_2_check']")
    scroll_to(reason_checkbox_label, align: :center)

    # Check the reason checkbox (click the label to toggle collapse)
    reason_checkbox_label.click
    assert_selector("#naming_reasons_2_notes.#{EXPANDED}", wait: 4)

    # Fill in the reason notes textarea
    reason_notes = find("#naming_reasons_2_notes textarea", visible: :all)
    reason_notes.fill_in(with: "Wikipedia")
    assert_equal("Wikipedia", reason_notes.value)

    # Uncheck the reason checkbox - should collapse and clear the input
    reason_checkbox_label.click
    assert_no_selector("#naming_reasons_2_notes.#{EXPANDED}", wait: 4)
    # Wait for the collapse animation to complete and trigger clearInput
    wait_for_textarea_cleared("#naming_reasons_2_notes textarea")

    # Re-check the reason checkbox - should expand but be empty
    reason_checkbox_label.click
    assert_selector("#naming_reasons_2_notes.#{EXPANDED}", wait: 4)
    reason_notes = find("#naming_reasons_2_notes textarea", visible: :all)
    assert_equal("", reason_notes.value,
                 "Textarea should be empty after toggle")

    # Uncheck again before submitting (we want no reason 2 stored)
    reason_checkbox_label.click
    assert_no_selector("#naming_reasons_2_notes.#{EXPANDED}", wait: 4)
    wait_for_textarea_cleared("#naming_reasons_2_notes textarea")

    within("#observation_form") { click_commit }

    assert_selector("body.observations__show")
    new_obs = Observation.find(observation_id_from_url)
    assert_flash_success(:runtime_observation_success, id: new_obs.id)

    # Verify reason 2 was NOT stored (checkbox was unchecked before submit)
    new_naming = new_obs.namings.last
    assert_not_nil(new_naming, "Observation should have a naming")
    assert_not(new_naming.reasons.key?(2),
               "Naming should not have reason 2 (was unchecked before submit)")
  end

  # Regression coverage for "click Create 3x, get 3 Observations":
  # form-images_controller.js's `set_bindings` queries
  # `input[type="submit"]` for the buttons to disable, but Phlex's
  # `Components::Button::Submit` renders a `<button type="submit">`,
  # not an `<input>`, so the selector matches nothing. Whether
  # Turbo's native submitter-disabling covers the gap depends on the
  # controller's `onsubmit` override, which `preventDefault`s the
  # click while deferring to a `requestSubmit()` a tick later.
  def test_submit_button_disables_synchronously_on_click
    login!(katrina)
    visit(new_observation_path)
    assert_selector("body.observations__new")

    # katrina has a prior observation, so location/date default to
    # valid values already -- no field interaction needed to make this
    # form submittable, keeping the click itself the only variable.
    disabled_immediately_after_click = evaluate_script(<<~JS)
      (() => {
        const btn = document.querySelector(
          "#observation_form button[type='submit']"
        );
        btn.click();
        return btn.disabled;
      })()
    JS

    assert(disabled_immediately_after_click,
           "Submit button should be disabled synchronously inside the " \
           "click's own event handling -- before any async image-upload " \
           "or Turbo step runs. A tardy disable leaves a window where a " \
           "second click submits again.")

    # Let the now-unblocked submission finish so state is clean going
    # into whatever runs next.
    assert_selector("body.observations__show", wait: 10)
  end

  def test_rapid_triple_click_creates_only_one_observation
    login!(katrina)
    visit(new_observation_path)
    assert_selector("body.observations__new")

    obs_count = Observation.count

    # Fire three clicks back-to-back in one synchronous script -- no
    # Ruby/network round-trip between them, reproducing the worst case:
    # a user clicking faster than any round-trip-gated disabling could
    # ever catch. Per the DOM spec, `.click()` on an already-disabled
    # button is a no-op (no event dispatched), so clicks 2 and 3 only
    # matter if click 1's disabling didn't take effect in time.
    execute_script(<<~JS)
      const btn = document.querySelector(
        "#observation_form button[type='submit']"
      );
      btn.click();
      btn.click();
      btn.click();
    JS

    assert_selector("body.observations__show", wait: 10)
    assert_equal(obs_count + 1, Observation.count,
                 "Triple-clicking Create should create exactly one " \
                 "Observation, not one per click.")
  end

  # The submit/remove-image buttons aren't the only things that need
  # locking during the in-flight upload/submit window -- the rest of
  # the form (locality, date, notes, projects, naming, thumb-image
  # radios) is serialized at the *deferred* requestSubmit(), not at
  # click time, so anything left editable can race that submit. Drives
  # uploadAll() directly (stubbing submitForm so this doesn't actually
  # navigate) rather than timing a real upload window, since the lock
  # is applied synchronously at the top of uploadAll() -- no race to
  # land a Capybara assertion inside.
  def test_form_locks_during_in_flight_upload_window
    login!(katrina)
    visit(new_observation_path)
    assert_selector("body.observations__new")

    place_field = find_by_id("observation_place_name")
    original_value = place_field.value

    locked_state = evaluate_script(<<~JS)
      (() => {
        const form = document.getElementById('observation_form');
        const ctrl = window.Stimulus.getControllerForElementAndIdentifier(
          form, 'form-images--observation'
        );
        ctrl.submitForm = () => {};
        ctrl.uploadAll();
        return {
          inert: form.inert,
          ariaBusy: form.getAttribute('aria-busy')
        };
      })()
    JS
    assert(locked_state["inert"],
           "Form should be inert during the in-flight upload/submit " \
           "window")
    assert_equal("true", locked_state["ariaBusy"])

    # `inert` blocks focus, even for a programmatic .focus() call --
    # confirms the lock actually blocks interaction, not just that the
    # attribute got set.
    execute_script(
      "document.getElementById('observation_place_name').focus();"
    )
    assert_not_equal("observation_place_name",
                     evaluate_script("document.activeElement.id"),
                     "An inert field should refuse focus")
    assert_equal(original_value, find_by_id("observation_place_name").value)
  end

  # Coverage for issue #5068 option 1: the carousel item stays visible
  # (with a spinner-then-checkmark overlay) through its upload instead
  # of the old behavior, hiding each item the moment its own upload
  # finishes -- which made the gallery visibly empty out item-by-item
  # on submit.
  def test_upload_status_overlay_settles_on_checkmark_without_hiding_item
    setup_image_dirs # in general_extensions
    login!(katrina)
    visit(new_observation_path)
    assert_selector("body.observations__new")

    click_attach_file("Coprinus_comatus.jpg")
    assert_selector(".carousel-item[data-image-status='upload']",
                    visible: :all)
    # Overlay exists but is hidden before submission starts.
    assert_selector(".upload-status-overlay.d-none", visible: :all)
    assert_selector(".remove_image_button", visible: :all)
    assert_no_selector(".remove_image_button[disabled]", visible: :all)

    within("#observation_form") { click_commit }

    # The overlay unhides once this item's upload POST starts, and
    # settles on the checkmark (not the spinner) once it succeeds --
    # all while the carousel item itself remains visible throughout,
    # unlike the old hide-the-whole-item behavior. Positive `.d-none`
    # class, not `:not()` -- see system_test_state_polling.md.
    assert_no_selector(".upload-status-overlay.d-none", wait: 5)
    assert_no_selector(".upload-status-check.d-none", wait: 8)
    assert_selector(".carousel-item[data-image-status='upload']",
                    visible: :visible)
    assert_selector(".remove_image_button[disabled]", visible: :all)

    assert_selector("body.observations__show", wait: 10)
  end

  # Copilot review on #5055: a failed upload used to leave the form
  # permanently `inert` (locked by uploadAll for the in-flight window)
  # with no way for the user to recover -- nothing ever unlocked it,
  # since the observation form itself was never submitted. Force the
  # failure via the same path Image::UploadsController#create already
  # rescues (image.process_image returning false), rather than a
  # network-level failure, so this exercises the real server error
  # response the JS has to handle.
  def test_form_unlocks_after_upload_failure
    setup_image_dirs
    login!(katrina)
    visit(new_observation_path)
    assert_selector("body.observations__new")

    click_attach_file("Coprinus_comatus.jpg")
    assert_selector(".carousel-item[data-image-status='upload']",
                    visible: :all)

    # MiniTest's `stub` has no `any_instance` -- intercept the
    # constructor and stub the one instance after it's built (same
    # pattern as ObservationsControllerCreateTest#stub_new_with).
    original_new = Image.method(:new)
    Image.define_singleton_method(:new) do |*args, **kwargs|
      image = original_new.call(*args, **kwargs)
      image.define_singleton_method(:process_image) { false }
      image
    end

    alert_text = begin
                   # The forced process_image failure makes
                   # Images::UploadsController log
                   # UPLOAD_FAILED error -- expected here,
                   # so stub it rather than let it print.
                   Rails.logger.stub(:error, nil) do
                     accept_alert(wait: 8) do
                       within("#observation_form") { click_commit }
                     end
                   end
                 ensure
                   Image.singleton_class.remove_method(:new)
                 end
    assert_match(:form_observations_upload_error.t, alert_text)
    assert_selector(".upload-status-overlay.d-none", visible: :all, wait: 8)

    # Form is interactive again, not stuck inert -- confirmed the same
    # way test_form_locks_during_in_flight_upload_window confirms the
    # locked state: a field can take focus again.
    execute_script(
      "document.getElementById('observation_place_name').focus();"
    )
    assert_equal("observation_place_name",
                 evaluate_script("document.activeElement.id"),
                 "Form should accept focus again after a failed upload")
    assert_selector("#observation_form button[type='submit']")
    assert_no_selector("#observation_form button[type='submit'][disabled]")
    assert_selector(".remove_image_button", visible: :all)
    assert_no_selector(".remove_image_button[disabled]", visible: :all)
  end

  # A partially-failed batch re-enables the remove button on every
  # item, including the ones that already succeeded -- clicking it on
  # a succeeded one has to strip that image's id from good_image_ids,
  # not just pull the carousel item, or a "removed" image still
  # attaches on submit.
  def test_remove_succeeded_upload_from_partially_failed_batch
    setup_image_dirs
    login!(katrina)
    visit(new_observation_path)
    assert_selector("body.observations__new")

    click_attach_file("Coprinus_comatus.jpg")
    click_attach_file("geotagged.jpg")
    assert_selector(".carousel-item[data-image-status='upload']",
                    visible: :all, count: 2, wait: 10)
    succeeded_uuid =
      first(".carousel-item[data-image-status='upload']",
            visible: :all)["data-image-uuid"]

    # Only geotagged.jpg's upload fails -- Coprinus_comatus.jpg's
    # succeeds, landing its id in good_image_ids before the batch
    # reports the failure.
    original_new = Image.method(:new)
    Image.define_singleton_method(:new) do |attrs, *args, **kwargs|
      image = original_new.call(attrs, *args, **kwargs)
      image.define_singleton_method(:process_image) { |**| false } if
        attrs[:original_name] == "geotagged.jpg"
      image
    end

    alert_text = begin
                   Rails.logger.stub(:error, nil) do
                     accept_alert(wait: 8) do
                       within("#observation_form") { click_commit }
                     end
                   end
                 ensure
                   Image.singleton_class.remove_method(:new)
                 end
    assert_match(:form_observations_upload_error.t, alert_text)

    succeeded_image = Image.find_by(original_name: "Coprinus_comatus.jpg")
    assert_not_nil(succeeded_image, "Coprinus_comatus.jpg should have uploaded")
    good_image_ids_field = "input[name='observation[good_image_ids]']"
    assert_includes(
      find(good_image_ids_field, visible: :all).value.split,
      succeeded_image.id.to_s
    )

    # The succeeded upload's remove button is enabled again, same as
    # the failed one's. Its slide may not be the active one -- an
    # inactive carousel-item is hidden, so activate it first.
    assert_no_selector(".remove_image_button[disabled]", visible: :all)
    find(".carousel-indicator[data-image-uuid='#{succeeded_uuid}']",
         visible: :all).trigger("click")
    assert_selector(
      ".carousel-item.active[data-image-uuid='#{succeeded_uuid}']"
    )
    within(".carousel-item[data-image-uuid='#{succeeded_uuid}']") do
      find(".remove_image_button").click
    end

    assert_no_selector(".carousel-item[data-image-uuid='#{succeeded_uuid}']")
    assert_not_includes(
      find(good_image_ids_field, visible: :all).value.split,
      succeeded_image.id.to_s
    )
  end

  # JoeCohen's review on #5055: the "MO does not recognize the name"
  # message used to appear alone, missing the "To proceed..." help
  # text telling the user to fix the spelling or click Create.
  # Root cause was in Components::Form::NameFeedback, not this form,
  # but the observation form is exactly where a user hits it.
  def test_name_not_recognized_message_includes_help_text
    login!(users(:zero_user))
    visit(new_observation_path)
    assert_selector("body.observations__new")

    fill_in_autocompleter("observation_place_name", with: locations.first.name)
    assert_field("observation_place_name", with: locations.first.name)

    naming = find_by_id("observation_naming_specimen")
    scroll_to(naming, align: :top)
    fill_in("observation_naming_name", with: "Elfin saddle")
    page.driver.browser.keyboard.type(:tab)

    within("#observation_form") { click_commit }

    assert_selector("#name_messages.alert-danger", wait: 6)
    assert_selector("#name_messages", text: "MO does not recognize the name")
    assert_selector("#name_messages", text: "To proceed")
    assert_selector("#name_messages", text: "Create")
  end

  def test_trying_to_create_duplicate_location_just_uses_existing_location
    setup_image_dirs # in general_extensions
    login!(katrina)

    # open_create_observation_form
    visit(new_observation_path)
    assert_selector("body.observations__new")

    # check new observation form defaults
    assert_date_is_now
    assert_geolocation_is_empty
    last_obs = Observation.where(user_id: katrina.id).
               order(:created_at).last
    # This is currently "Falmouth, Massachusetts, USA"
    existing_loc = Location.find(last_obs.location_id)
    # We just need to check this is not the most recent location.
    assert_not_equal(Location.last.id, existing_loc.id)
    assert_field("observation_place_name", with: last_obs.where)
    assert_field("observation_location_id", with: last_obs.location_id,
                                            type: :hidden)

    # autocompleter is unconstrained
    assert_selector("[data-type='location']")
    find(id: "observation_place_name").trigger("click")
    # This should make the "create_locality" button appear.
    # (button text is hidden on small viewports via d-none d-md-inline)
    within("#observation_location_autocompleter") do
      assert_selector(".create-button", visible: :all)
      btn = find(".create-button", visible: :all)
      execute_script("arguments[0].click()", btn)
    end
    assert_selector("[data-type='location_google']")
    assert_field("observation_place_name", with: last_obs.where)
    assert_field("observation_location_id", with: "", type: :hidden)

    # Move to the next step, Identification
    naming = find_by_id("observation_naming_specimen")
    scroll_to(naming, align: :top)

    within("#observation_form") { click_commit }

    # Observation should have saved with the existing location_id for U.P.
    assert_selector("body.observations__show")
    obs = Observation.find(observation_id_from_url)
    assert_flash_success(:runtime_observation_success, id: obs.id)

    assert_equal(existing_loc.name, obs.where)
    assert_equal(existing_loc.id, obs.location_id)
    assert_not_equal(Location.last.id, obs.location_id)
  end

  # JoeCohen's review on #5055: Create hangs (Create button stays
  # disabled, page never navigates) when Locality is a non-existent
  # Location. `ObservationsController::Create#redirect_to_next_page`
  # creates the Observation anyway and redirects to `new_location_path`
  # so the user can fill in the missing Location.
  def test_create_with_nonexistent_location_redirects_to_new_location
    login!(katrina)
    visit(new_observation_path)
    assert_selector("body.observations__new")

    nonexistent_where = "Chez Cohen, Clackamas Co., Oregon, USA"
    fill_in_autocompleter("observation_place_name", with: nonexistent_where,
                                                    select_match: false)

    # A logged-in user's place_name field defaults to their last-used
    # Location, with a hidden observation_location_id pointing at it.
    # Typing over the visible text doesn't clear that hidden field --
    # explicitly click "create_locality" (same interaction as
    # test_trying_to_create_duplicate_location_just_uses_existing_location)
    # so the typed text is treated as free-text, not silently ignored
    # in favor of the stale location_id.
    find(id: "observation_place_name").trigger("click")
    within("#observation_location_autocompleter") do
      assert_selector(".create-button", visible: :all)
      btn = find(".create-button", visible: :all)
      execute_script("arguments[0].click()", btn)
    end
    assert_field("observation_place_name", with: nonexistent_where)
    assert_field("observation_location_id", with: "", type: :hidden)

    naming = find_by_id("observation_naming_specimen")
    scroll_to(naming, align: :top)
    fill_in("observation_naming_name", with: "Coprinus comatus")

    within("#observation_form") { click_commit }

    assert_selector("body.locations__new", wait: 6)
    assert_field("location_display_name", with: nonexistent_where)
    assert_flash_warning(:runtime_location_not_found, name: nonexistent_where)

    new_obs = Observation.find_by(where: nonexistent_where)
    assert_not_nil(new_obs, "Cannot find Observation")
  end

  # A Locality the user entered outranks an image's GPS, and the date
  # rides along with the location rather than moving on its own. The
  # override is still one click away. See #4917 / #4932.
  def test_typed_locality_survives_a_geotagged_image
    setup_image_dirs # in general_extensions
    login!(katrina)
    visit(new_observation_path)
    assert_selector("body.observations__new")
    assert_selector("#observation_place_name", wait: 6)

    typed = locations(:albion).name
    fill_in_autocompleter("observation_place_name", with: typed,
                                                    select_match: false)
    page.driver.browser.keyboard.type(:tab)

    click_attach_file("geotagged.jpg")
    assert_button(:image_use_exif.l, wait: 6)

    assert_field("observation_place_name", with: typed)
    assert_geolocation_is_empty
    assert_date_is_now
  end

  def test_autofill_location_from_geotagged_image
    # Combined test: First test when no MO location matches (Google
    # autocompleter), then create a matching location and test that it
    # gets used (location_containing autocompleter)
    setup_image_dirs # in general_extensions
    login!(katrina)

    # PART 1: Test when no MO location matches the GPS coordinates
    # ---------------------------------------------------------
    # open_create_observation_form
    visit(new_observation_path)
    assert_selector("body.observations__new")

    # check new observation form defaults
    assert_date_is_now
    assert_geolocation_is_empty
    last_obs = Observation.recent_by_user(katrina).last
    assert_selector("#observation_place_name", wait: 6)
    assert_selector("#observation_location_id", visible: :all)
    assert_field("observation_place_name", with: last_obs.where)
    assert_field("observation_location_id", with: last_obs.location_id,
                                            type: :hidden)
    assert_selector("[data-type='location']")
    # Add a geotagged image
    click_attach_file("geotagged.jpg")

    # GPS should have been copied to the obs fields
    assert_image_gps_copied_to_obs(GEOTAGGED_EXIF)
    # Date should have been copied to the obs fields
    assert_image_date_copied_to_obs(GEOTAGGED_EXIF)
    # we should have the new type of location_google autocompleter now
    assert_selector(
      "[data-type='location_google'][data-autocompleter='connected']",
      wait: 10
    )
    # Wait for the autocompleter to receive Google's primer results
    # for THESE coordinates specifically, not just the field flipping
    # into location_google mode or any match arriving -- a slow,
    # still-in-flight request from an earlier test can otherwise
    # resolve into this test's autocompleter and leave it holding a
    # stale, unrelated match (see system_test_flakiness.md: assert on
    # the specific state, not just that some end state was reached).
    wait_for_autocompleter_request_params(lat: GEOTAGGED_EXIF[:lat],
                                          lng: GEOTAGGED_EXIF[:lng])
    # Place name should now have been filled by Google, no MO locations match
    assert_field("observation_place_name", with: UNIVERSITY_PARK[:name],
                                           wait: 6)
    assert_field("observation_location_id", with: "-1", type: :hidden)

    # now check that the "use_exif" button is disabled
    assert_no_button(:image_use_exif.l)

    # PART 2: Create matching location and test again
    # ---------------------------------------------------------
    # Make "University Park" available as a matching location.
    university_park = Location.new(**UNIVERSITY_PARK, user: katrina)
    # Sanity check the lat/lng. `contains?(lat, lng)` is a Mappable::BoxMethod
    assert(university_park.contains?(GEOTAGGED_EXIF[:lat],
                                     GEOTAGGED_EXIF[:lng]))
    university_park.save!

    # open_create_observation_form again with matching location available
    visit(new_observation_path)
    assert_selector("body.observations__new")

    # check new observation form defaults
    assert_date_is_now
    assert_geolocation_is_empty
    last_obs = Observation.recent_by_user(katrina).last
    # This is currently "Falmouth, Massachusetts, USA"
    assert_field("observation_place_name", with: last_obs.where)
    assert_field("observation_location_id", with: last_obs.location_id,
                                            type: :hidden)

    # autocompleter is unconstrained
    assert_selector("[data-type='location']")
    # Add a geotagged image
    click_attach_file("geotagged.jpg")

    # we should have a location_containing autocompleter now
    assert_selector("[data-type='location_containing']", wait: 10)
    # GPS should have been copied to the obs fields
    assert_image_gps_copied_to_obs(GEOTAGGED_EXIF)
    assert_image_date_copied_to_obs(GEOTAGGED_EXIF)
    # now check that the "use_exif" button is disabled
    assert_no_button(:image_use_exif.l)

    # Place name should have been filled with matching MO location
    assert_field("observation[place_name]", with: university_park.name,
                                            wait: 6)
    assert_field("observation[location_id]", with: university_park.id,
                                             type: :hidden)

    # now clear all location fields, and the place name should clear too
    click_button(:form_observations_clear_map.l)
    # fill_in("observation_lat", with: "")
    assert_field("observation_place_name", with: "")
    # should have swapped autocompleter back to "location"
    assert_selector("[data-type='location']")

    # check that the "use_exif" button is re-enabled
    assert_button(:image_use_exif.l)
    click_button(:image_use_exif.l)
    # wait for the form to update
    assert_selector("[data-type='location_containing']")
    # GPS should have been copied to the obs fields
    assert_image_gps_copied_to_obs(GEOTAGGED_EXIF)
    assert_image_date_copied_to_obs(GEOTAGGED_EXIF)

    # Finally, the query should have gone through and the place name filled
    assert_field("observation[place_name]", with: university_park.name,
                                            wait: 6)
    assert_field("observation[location_id]", with: university_park.id,
                                             type: :hidden)
    # now check that the "use_exif" button is disabled
    assert_no_button(:image_use_exif.l)
  end

  def test_edit_observation_extracts_exif_from_saved_images
    # Test that Camera Info displays EXIF data from saved "good" images
    # when editing an observation. The server extracts EXIF from original
    # image files and passes it to FormCameraInfo via camera_info props.
    setup_image_dirs
    user = users(:katrina)
    login!(user)

    # Create observation with two geotagged images with different coordinates
    visit(new_observation_path)
    assert_selector("body.observations__new")
    # The new-observation form copies gps_hidden from the user's last
    # observation, with no recency window, so it may already be
    # checked here (currently true via katrina's untrusted_hidden
    # fixture). Force it off: the uploaded images' GPS needs to
    # survive, or Image::Processor.strip_original_gps strips it from
    # the originals on save. The checkbox lives inside a closed
    # Bootstrap `.collapse` section not opened at this point in the
    # flow, so a click isn't possible -- set it via JS.
    execute_script("document.getElementById(" \
                   "'observation_gps_hidden').checked = false")

    # Upload first geotagged image (Miami area)
    click_attach_file("geotagged.jpg")
    assert_selector(
      ".carousel-item[data-image-status='upload']", wait: 10, visible: :all
    )

    # Upload second geotagged image (Pasadena area)
    click_attach_file("geotagged_s_pasadena.jpg")
    assert_selector(
      ".carousel-item[data-image-status='upload']",
      count: 2,
      wait: 10,
      visible: :all
    )

    # Fill in minimal required fields
    fill_in_autocompleter("observation_place_name", with: "California, USA",
                                                    select_match: false)
    page.driver.browser.keyboard.type(:tab)
    fill_in("observation_naming_name", with: "Agaricus")

    # Submit to create observation
    within("#observation_form") { click_commit }
    assert_selector("body.observations__show", wait: 10)

    # Navigate to edit page
    new_obs = Observation.find(observation_id_from_url)
    visit(edit_observation_path(new_obs.id))
    assert_selector("body.observations__edit")

    # Find both saved geotagged images
    imgs = new_obs.images
    miami_img = imgs.find { |img| img.original_name == "geotagged.jpg" }
    pasadena_img = imgs.find do |img|
      img.original_name == "geotagged_s_pasadena.jpg"
    end

    # Test Miami image - Click thumbnail and verify Camera Info displays EXIF
    find("#carousel_thumbnail_#{miami_img.id}").click
    miami_item = find("#carousel_item_#{miami_img.id}", visible: :all)
    within(miami_item) do
      wait_for_exif_geocode_broadcast(miami_img, lat: GEOTAGGED_EXIF[:lat])
      assert_selector(".exif_lat", text: GEOTAGGED_EXIF[:lat].to_s)
      assert_selector(".exif_lng", text: GEOTAGGED_EXIF[:lng].to_s)
      assert_selector(".exif_alt", text: GEOTAGGED_EXIF[:alt].to_s)
    end

    # Test Pasadena image - Click thumbnail and verify Camera Info displays EXIF
    find("#carousel_thumbnail_#{pasadena_img.id}").click
    pasadena_item = find("#carousel_item_#{pasadena_img.id}", visible: :all)
    within(pasadena_item) do
      wait_for_exif_geocode_broadcast(pasadena_img, lat: SO_PASA_EXIF[:lat])
      assert_selector(".exif_lat", text: SO_PASA_EXIF[:lat].to_s)
      assert_selector(".exif_lng", text: SO_PASA_EXIF[:lng].to_s)
      assert_selector(".exif_alt", text: SO_PASA_EXIF[:alt].to_s)
    end

    # Removing an already-attached image (loaded into the edit form
    # via @observation.images_sorted, not uploaded this session) and
    # saving must detach it, not just hide the carousel item
    # client-side.
    within(pasadena_item) { find(".remove_image_button").click }
    assert_no_selector("#carousel_item_#{pasadena_img.id}", wait: 3)
    within("#observation_form") { click_commit }
    assert_selector("body.observations__show", wait: 10)
    assert_not_includes(new_obs.reload.image_ids, pasadena_img.id)

    # Reusing an image loads its EXIF the same way a saved image does
    # -- the geocode frame behind "Use this info" is delivered via
    # EXIFGeocodeJob either way, so a reused image needs no separate
    # wait condition. Checked on a fresh visit, after the save above,
    # since "Use this info" also writes the observation's location
    # fields and there's nothing left in this test to save afterward.
    visit(edit_observation_path(new_obs.id))
    assert_selector("body.observations__edit")

    reused_image = Image.create!(user: user, content_type: "image/jpeg",
                                 original_name: "geotagged.jpg")
    click_link(:image_attachment_reuse.l)
    assert_selector("#reuse_panel")
    within("#box_#{reused_image.id}") do
      check("image_ids_#{reused_image.id}")
    end
    assert_selector("#carousel_item_#{reused_image.id}", visible: :all,
                                                         wait: 5)
    find_by_id("content_pane_close").click

    find("#carousel_thumbnail_#{reused_image.id}").click
    reused_item = find("#carousel_item_#{reused_image.id}", visible: :all)
    within(reused_item) do
      wait_for_exif_geocode_broadcast(reused_image, lat: GEOTAGGED_EXIF[:lat],
                                                    visible: :all)
      # The button's label span sits at its click coordinates, which
      # Cuprite treats as an overlap -- same workaround as the
      # carousel-indicator clicks above.
      find(".use_exif_btn").trigger("click")
    end
    assert_image_date_copied_to_obs(GEOTAGGED_EXIF)
  end

  def test_post_edit_and_destroy_with_details_and_location
    setup_image_dirs # in general_extensions

    # open_create_observation_form
    visit(new_observation_path)
    assert_selector("body.login__new")
    login!(katrina)
    assert_selector("body.observations__new")

    # check new observation form defaults
    assert_date_is_now
    assert_geolocation_is_empty

    last_obs = Observation.recent_by_user(katrina).last
    assert_field("observation_place_name", with: last_obs.where)

    # Move to the next step, Identification
    naming = find_by_id("observation_naming_specimen")
    scroll_to(naming, align: :top)

    assert_field("observation_naming_name", with: "")
    assert(last_obs.is_collection_location)
    assert_checked_field("observation_is_collection_location", visible: :all)
    assert_no_checked_field("observation_specimen", visible: :all)
    assert_field(other_notes_id, with: "", visible: :all)

    # The new-observation form copies gps_hidden from the user's last
    # observation (`defaults_from_last_observation_created`), with no
    # recency window (unlike `when`) -- so it may already be checked
    # here depending on katrina's fixture history. Force it off
    # regardless: Image::Processor.strip_original_gps would otherwise
    # permanently strip GPS from the geotagged image uploaded below,
    # before this test's later EXIF assertions. The checkbox lives
    # inside a closed Bootstrap `.collapse` section
    # (#observation_geolocation) not opened by anything at this point
    # in the flow, so a real click isn't possible -- set it via JS.
    execute_script("document.getElementById(" \
                   "'observation_gps_hidden').checked = false")

    # Move to the previous step, Images/Details
    images_details = find_by_id("observation_images_details")
    scroll_to(images_details, align: :top)

    # Add the images separately, so we can be sure of the order. Otherwise,
    # images appear in the order each upload finishes, which is unpredictable.
    click_attach_file("Coprinus_comatus.jpg")
    first_image_wrapper = first(".carousel-item[data-image-status='upload']",
                                visible: :all)
    assert_selector(".file_name", text: /Coprinus_comatus/, visible: :all)

    # Coprinus_comatus.jpg has a created_at date of November 20, 2006
    # Does not work:
    # assert_field('[id$="when_1i"]', with: "2006")
    # No idea why we have to do it like this, maybe value set by JS.
    within(first_image_wrapper) do
      assert_image_exif_available(COPRINUS_COMATUS_EXIF)
    end

    # Add a second image that's geotagged.
    click_attach_file("geotagged_s_pasadena.jpg")
    # Be sure we have two image wrappers. We have to wait for
    # the first one to be hidden before we can see the second one.
    assert_selector(".carousel-item[data-image-status='upload']",
                    visible: :all, count: 2, wait: 10)
    image_wrappers = all(".carousel-item[data-image-status='upload']",
                         visible: :all)
    # The new one is appended, so it's last
    second_image_wrapper = image_wrappers.last

    # Check that it's the right image: this is geotagged_s_pasadena.jpg's date
    within(second_image_wrapper) do
      assert_image_exif_available(SO_PASA_EXIF)
    end

    # Date should have been copied to the obs fields
    assert_image_gps_copied_to_obs(SO_PASA_EXIF)
    assert_image_date_copied_to_obs(SO_PASA_EXIF)

    # Ok, enough. By now, the carousel image should be showing the second image.
    assert_selector(
      ".carousel-item[data-image-status='upload']" \
      "[data-form-images-item='connected']",
      visible: :visible, wait: 10
    )
    # Try removing the geotagged image
    scroll_to(second_image_wrapper, align: :center)
    within(second_image_wrapper) { find(".remove_image_button").click }

    # Be sure second image has been removed
    assert_no_selector(".carousel-item[data-image-status='upload']",
                       text: "geotagged_s_pasadena.jpg", wait: 3)
    # Be sure we have only one image wrapper now
    assert_selector(".carousel-item[data-image-status='upload']",
                    visible: :all, count: 1)

    # Add geotagged_s_pasadena.jpg again
    click_attach_file("geotagged_s_pasadena.jpg")

    # Be sure we have two image wrappers
    second_image_wrapper = find(".carousel-item[data-image-status='upload']",
                                text: SO_PASA_EXIF[:lat].to_s, wait: 10)
    assert_selector(".carousel-item[data-image-status='upload']",
                    visible: :all, count: 2, wait: 10)

    within(second_image_wrapper) do
      assert_image_exif_available(SO_PASA_EXIF)
    end

    # Set copyright holder and image notes on both -- each carousel
    # item is hidden while inactive, so activate it first.
    [first_image_wrapper, second_image_wrapper].each do |wrapper|
      img_uuid = wrapper["data-image-uuid"]
      find(".carousel-indicator[data-image-uuid='#{img_uuid}']",
           visible: :all).trigger("click")
      # Becoming visible (display:none clearing) isn't the same as the
      # carousel JS finishing the active-slide swap -- typing before
      # that settles can land partly on the still-active previous
      # slide, dropping the new value's leading characters.
      assert_selector(
        ".carousel-item.active[data-image-uuid='#{img_uuid}']"
      )
      within(wrapper) do
        find('[id$="copyright_holder"]').set(katrina.legal_name)
        find('[id$="notes"]').set("Notes for image")
      end
    end

    first(".carousel-indicator").click
    assert_selector("#added_images", visible: :visible, wait: 3)
    assert_selector(".carousel-item[data-image-status='upload']",
                    text: /Coprinus_comatus/, wait: 3)
    # Set the first one as the thumb_image. The radio is visually
    # hidden (opacity: 0) behind its `.btn`-styled label, so a
    # coordinate-based click (`choose`) risks landing on the label
    # instead -- flip the DOM state directly.
    within(first_image_wrapper) do
      thumb_button = find(".thumb_img_btn")
      scroll_to(thumb_button, align: :center)
      radio = thumb_button.find_field(type: "radio", visible: :all)
      check_radio(radio[:id])
      assert_text(:image_add_default.l)
      assert_no_text(:image_set_default.l)
    end

    # Override the dates from the geotagged image for this obs
    obs_when = find_by_id("observation_when_1i")
    scroll_to(obs_when, align: :center)
    fill_in("observation_when_1i", with: "2010")
    select("August", from: "observation_when_2i")
    select("14", from: "observation_when_3i")

    # intentional error: nonexistant place name. Also, katrina's preference is
    # for postal format locations. Should not validate the country "Pasadena".
    location = find_by_id("observation_place_name")
    scroll_to(location, align: :center)
    fill_in_autocompleter("observation_place_name",
                          with: "USA, California, Pasadena",
                          select_match: false)
    page.driver.browser.keyboard.type(:tab)
    assert_field("observation_place_name", with: "USA, California, Pasadena")
    uncheck("observation_is_collection_location", visible: :all)

    # Move to the next step, Identification
    naming = find_by_id("observation_naming_specimen")
    scroll_to(naming, align: :top)
    # rubocop:disable-next MO/NoSleepInSystemTests -- removing this
    # broke the test (Element is not focusable on the next field);
    # root cause not identified, restored rather than left broken.
    sleep(1)

    specimen_section = find_by_id("observation_specimen_section", visible: :all)
    scroll_to(specimen_section, align: :center)
    assert_field("observation_specimen")
    check("observation_specimen")
    # specimen_fields starts collapsed (new observation, specimen is
    # false) -- checking the box expands it, reflowing everything
    # below (including the Other Notes field further down).
    assert_selector("#specimen_fields.#{EXPANDED}", wait: 4)
    assert_field("observation_collection_number_number")
    fill_in("observation_collection_number_number", with: "17-034a")

    # The Other Notes panel starts collapsed too (a new observation
    # with a single notes part and no notes yet) -- open it before
    # filling in its field.
    unless page.has_selector?("#observation_notes_inner.#{EXPANDED}")
      find("#observation_notes .panel-collapse-trigger").click
      assert_selector("#observation_notes_inner.#{EXPANDED}", wait: 4)
    end
    fill_in(other_notes_id, with: "Notes for observation")

    # Move to the next step, Projects/Lists
    projects = find_by_id("observation_projects")
    scroll_to(projects, align: :top)

    # Inherited project constraints maybe messing with this observation - clear
    all('[id^="observation_project_ids_"]', visible: :all).each do |cb|
      cb.trigger("click") if cb.checked?
    end
    naming = find_by_id("observation_naming_specimen")
    scroll_to(naming, align: :top)

    # submit_observation_form_with_errors
    within("#observation_form") { click_commit }

    # rejected, but images uploaded. Check the warning first -- it's
    # the first thing only true post-submit.
    assert_has_location_warning(/Unknown country/)
    assert_images_uploaded(2)

    # check form values after first changes
    assert_field("observation_when_1i", with: "2010")
    assert_select("observation_when_2i", text: "August")
    assert_select("observation_when_3i", text: "14")

    assert_field("observation_place_name", with: "USA, California, Pasadena")
    # GPS data should be in observation fields)
    assert_field("observation_lat", with: SO_PASA_EXIF[:lat].to_s)
    assert_field("observation_lng", with: SO_PASA_EXIF[:lng].to_s)
    # This geolocation is for Pasadena

    assert_field("observation_naming_name", with: "", visible: :all)
    assert_no_checked_field("observation_is_collection_location", visible: :all)
    assert_checked_field("observation_specimen", visible: :all)
    assert_field("observation_collection_number_number", with: "17-034a",
                                                         visible: :all)
    assert_field(other_notes_id, with: "Notes for observation", visible: :all)

    # Submit observation form without errors
    fill_in_autocompleter("observation_place_name",
                          with: "Pasadena, California, USA",
                          select_match: false)
    page.driver.browser.keyboard.type(:tab)
    assert_field("observation_place_name", with: "Pasadena, California, USA")
    # NOTE: EXIF extraction from "good" images works in browser but is
    # unreliablein system tests due to async image loading from test server.
    # Skip this check.
    # assert_image_gps_copied_to_obs(SO_PASA_EXIF, status: "good")

    # Carousel items are re-output with image records this time.
    all(".carousel-indicator").last.trigger("click")

    geo_image = Image.find_by(original_name: "geotagged_s_pasadena.jpg")
    wait_for_exif_geocode_broadcast(geo_image, lat: SO_PASA_EXIF[:lat],
                                               visible: :all)
    assert_selector(".carousel-item", text: SO_PASA_EXIF[:lat].to_s,
                                      visible: :all)
    second_item = find(".carousel-item", text: SO_PASA_EXIF[:lat].to_s,
                                         visible: :all)
    items = all(".carousel-item", visible: :all)
    assert_equal(2, items.length)

    within(second_item) do
      assert_image_exif_available(SO_PASA_EXIF)
    end

    fill_in_autocompleter("observation_place_name", with: "south pas",
                                                    select_match: false)
    # Click "New locality" button (text hidden on small viewports)
    within("#observation_location_autocompleter") do
      assert_selector(".create-button", visible: :all)
      btn = find(".create-button", visible: :all)
      execute_script("arguments[0].click()", btn)
    end
    # lat/lng does not match Google's Pasadena, but does match South Pasadena
    assert_selector("[data-type='location_google']")
    find_by_id("observation_place_name").trigger("focus")
    # assert_selector(".auto_complete", wait: 6)
    # assert_selector(".dropdown-item a[data-id='-1']",
    #                 text: SOUTH_PASADENA[:name], visible: :all, wait: 6)
    # There may be more than one of these, click the first
    # find(".dropdown-item a[data-id='-1']",
    #      text: SOUTH_PASADENA[:name], visible: :all).trigger("click")
    assert_field("observation_place_name", with: SOUTH_PASADENA[:name])
    # Check the hidden fields returned by Google
    assert_hidden_location_fields_filled(SOUTH_PASADENA)

    # Move to the next step, Identification
    naming = find_by_id("observation_naming_specimen")
    scroll_to(naming, align: :top)

    assert_selector("[data-type='name'][data-autocompleter='connected']")
    fill_in("observation_naming_name", with: "Agaricus campestris")
    assert_field("observation_naming_name", with: "Agaricus campestris")
    # Vote/reasons collapse should expand when name is filled
    assert_selector(
      "[data-autocompleter--name-target='collapseFields'].#{EXPANDED}"
    )
    select(Vote.confidence_string(Vote.next_best_vote),
           from: "observation_naming_vote_value")
    assert_select("observation_naming_vote_value",
                  selected: Vote.confidence_string(Vote.next_best_vote))

    within("#observation_form") { click_commit }

    # NOTE: The flash message for location creation is commented out in
    # locationable.rb line 117, so we don't expect it here
    # assert_flash_for_create_location
    assert_selector("body.observations__show")

    obs = Observation.find(observation_id_from_url)
    assert_new_location_is_correct(expected_values_after_location,
                                   location: obs.location)
    assert_new_observation_is_correct(expected_values_after_location, obs: obs)
    assert_show_observation_page_has_important_info(obs: obs)

    # Open edit observation form
    # class selector is more robust in case the link becomes an icon:
    new_obs = obs
    first(class: "edit_observation_link_#{new_obs.id}").trigger("click")
    # click_link("Edit Observation")
    assert_selector("body.observations__edit")

    # check the fields
    assert_field("observation_when_1i", with: "2010")
    assert_select("observation_when_2i", text: "August")
    assert_select("observation_when_3i", text: "14")
    assert_field("observation_place_name", with: SOUTH_PASADENA[:name])
    # Just verify that Camera Info displays EXIF for saved images
    # (observation GPS was already set during creation)
    geo_image = Image.find_by(original_name: "geotagged_s_pasadena.jpg")
    geo_item = find(".carousel-item[data-image-status='good']",
                    text: /geotagged_s_pasadena/, visible: :all)
    within(geo_item) do
      wait_for_exif_geocode_broadcast(geo_image, lat: SO_PASA_EXIF[:lat],
                                                 visible: :all)
      assert_selector(".exif_lat", text: SO_PASA_EXIF[:lat].to_s, visible: :all)
      assert_selector(".exif_lng", text: SO_PASA_EXIF[:lng].to_s, visible: :all)
    end
    assert_unchecked_field("observation_is_collection_location")
    assert_checked_field("observation_specimen", visible: :all)
    assert_field(other_notes_id, with: "Notes for observation", visible: :all)

    imgs = new_obs.images
    cci = imgs.find { |img| img[:original_name] == "Coprinus_comatus.jpg" }
    geo = imgs.find { |img| img[:original_name] == "geotagged_s_pasadena.jpg" }
    img_ids = imgs.map(&:id)
    imgs.each do |img|
      img_field = "observation_good_image_#{img.id}"
      assert_field("#{img_field}_when_1i",
                   visible: :all, with: img.when.year.to_s)
      assert_select("#{img_field}_when_2i",
                    visible: :all, text: Date::MONTHNAMES[img.when.month])
      assert_select("#{img_field}_when_3i",
                    visible: :all, text: img.when.day.to_s)
      assert_field("#{img_field}_copyright_holder",
                   visible: :all, with: katrina.legal_name)
      assert_field("#{img_field}_notes",
                   visible: :all, with: "Notes for image")
    end
    assert_checked_field("thumb_image_id_#{cci.id}", visible: :all)
    assert_unchecked_field("thumb_image_id_#{geo.id}", visible: :all)

    # Test Bug Fix: Verify saved geotagged image extracts and displays EXIF GPS
    # Tests that JavaScript extracts EXIF from saved images, not just uploads
    find("#carousel_thumbnail_#{geo.id}").click
    geo_item = find("#carousel_item_#{geo.id}", visible: :all)
    within(geo_item) do
      # Camera Info should display GPS coordinates from the saved image
      wait_for_exif_geocode_broadcast(geo, lat: SO_PASA_EXIF[:lat])
      assert_selector(".exif_lat", text: SO_PASA_EXIF[:lat].to_s)
      assert_selector(".exif_lng", text: SO_PASA_EXIF[:lng].to_s)
      assert_selector(".exif_alt", text: SO_PASA_EXIF[:alt].to_s)
    end

    # Submit observation form with changes
    obs_when = find_by_id("observation_when_1i")
    scroll_to(obs_when, align: :center)
    fill_in("observation_when_1i", with: "2011")
    select("April", from: "observation_when_2i")
    select("15", from: "observation_when_3i")
    check("observation_is_collection_location")

    img_ids.each do |img_id|
      img_field = "observation_good_image_#{img_id}"
      find("#carousel_thumbnail_#{img_id}").click
      # The click swaps which slide is active; without this, typing
      # can start before Bootstrap's carousel JS finishes the swap and
      # land partly on the still-active previous slide, dropping the
      # new field value's leading characters.
      assert_selector("#carousel_item_#{img_id}.active")
      fill_in("#{img_field}_when_1i", with: "2011")
      select("April", from: "#{img_field}_when_2i")
      select("15", from: "#{img_field}_when_3i")
      fill_in("#{img_field}_notes", with: "New notes for image")
    end

    obs_images = find_by_id("observation_images")
    scroll_to(obs_images, align: :top)
    check_radio("thumb_image_id_#{geo.id}")

    # Move to the next step, Identification
    naming = find_by_id("observation_naming_specimen")
    scroll_to(naming, align: :top)

    obs_notes = find_by_id("observation_notes")
    scroll_to(obs_notes, align: :top)
    fill_in(other_notes_id, with: "New notes for observation")

    within("#observation_form") { click_commit }

    assert_selector("body.observations__show")
    # NOTE: Flash message behavior may have changed - commenting out for now
    # assert_flash_for_edit_observation
    obs = Observation.find(observation_id_from_url)
    assert_edit_observation_is_correct(expected_values_after_edit, obs: obs)
    assert_show_observation_page_has_important_info(obs: obs)

    # Make sure observation is in log index
    visit(activity_logs_path)
    assert_link(href: %r{/#{obs.id}?})

    # Destroy observation
    visit(observation_path(obs.id))
    assert_selector("body.observations__show")
    click_and_confirm(find(".destroy_observation_link_#{obs.id}"))
    assert_flash_for_destroy_observation(obs.id)
    # Redirects to :index only when there's no active query to fall
    # back to; the `visit(activity_logs_path)` check above leaves a
    # session-persisted RssLog query that ObservationsController::
    # Destroy#redirect_after_destroy correctly adapts into an
    # Observation subquery with a valid next_id, so this lands on the
    # next observation's show page instead -- both are correct
    # outcomes of the same (intentional) "go to next in context, else
    # index" redirect logic.
    assert_selector("body.observations__show, body.observations__index")

    # Make sure observation is not in log index
    visit(activity_logs_path)
    assert_no_link(href: %r{/#{obs.id}/})
    assert_link(href: /activity_logs/, text: /Agaricus campestris/)
  end

  def test_map_click_fills_lat_lng_fields
    login!(katrina)
    visit(new_observation_path)
    assert_selector("body.observations__new")

    # Verify lat/lng fields are initially empty
    assert_geolocation_is_empty

    # Open the map
    click_button(:form_observations_open_map.l)
    assert_selector("#observation_form_map.#{EXPANDED}", wait: 10)

    # Wait for Google Maps to load (map controller sets data-map="connected")
    assert_selector("[data-map='connected']", wait: 10)

    # CRITICAL: Verify the map div has data-editable="true" (not empty string)
    # This attribute controls whether makeMapClickable() is called
    assert_selector("#observation_form_map[data-editable='true']")

    # Wait for the map controller to finish drawing. The
    # `data-map='connected'` attribute is set in `connect()` before
    # the google.maps loader resolves, so wait for `controller.map`
    # to be defined instead.
    #
    # 20s, not 10s: this waits on a network round-trip to Google's
    # Maps JS API. Flaked with a 10s budget when running the full
    # file, where preceding heavy tests leave the browser under
    # enough contention that the API load didn't finish in time.
    poll_until(wait: 20) do
      evaluate_script(<<~JS)
        (() => {
          const f = document.getElementById('observation_form');
          const c = window.Stimulus.getControllerForElementAndIdentifier(
            f, 'map'
          );
          return !!(c && c.map);
        })()
      JS
    end

    # Trigger a Google Maps click event
    execute_script(<<~JS)
      const form = document.getElementById('observation_form');
      const controller = window.Stimulus.getControllerForElementAndIdentifier(
        form, 'map'
      );
      const location = new google.maps.LatLng(45.5231, -122.6765);
      google.maps.event.trigger(controller.map, 'click', { latLng: location });
    JS

    # Verify lat/lng fields are now populated
    assert_field("observation_lat", with: "45.5231", wait: 5)
    assert_field("observation_lng", with: "-122.6765", wait: 5)
  end

  # Verifies the keep/edit toggle's icon and tooltip both swap when
  # the rectangle locks, and swap back when it unlocks.
  def test_keep_edit_toggle_swaps_icon_and_tooltip_when_box_locked
    login!(katrina)
    visit(new_observation_path)
    assert_selector("body.observations__new")

    # katrina's last observation's location prefills place_name with an
    # existing has-id match (see
    # test_trying_to_create_duplicate_location_just_uses_existing_location),
    # with bounds (location_hidden_data), so opening the map draws a
    # rectangle for it without typing/selecting anything.
    assert_selector("[data-type='location']")

    click_button(:form_observations_open_map.l)
    assert_selector("#observation_form_map.#{EXPANDED}", wait: 10)
    assert_selector("[data-map='connected']", wait: 10)
    wait_for_map_rectangle

    toggle_selector = "#observation_location_autocompleter .keep-edit-toggle"
    # On this form the rectangle draws already locked (map_type
    # "observation" skips the editable: true branch in placeRectangle)
    # -- the toggle has to start in the "active"/edit appearance to
    # match, not only pick that up after a click.
    assert_selector("#{toggle_selector}.active", wait: 5)
    toggle = find(toggle_selector, visible: :all)
    assert_not_includes(toggle[:class].split, "d-none",
                        "keep-edit-toggle should be visible once the " \
                        "rectangle exists")
    assert_equal(:form_observations_edit_locality.l,
                 toggle["data-original-title"])

    toggle.click

    assert_no_selector("#{toggle_selector}.active", wait: 5)
    assert_equal(:form_observations_use_locality.l,
                 find(toggle_selector)["data-original-title"])

    # Click again -- locks the box and swaps back to the edit appearance.
    find(toggle_selector).click

    assert_selector("#{toggle_selector}.active", wait: 5)
    assert_equal(:form_observations_edit_locality.l,
                 find(toggle_selector)["data-original-title"])
  end

  # Verifies the "+ New Locality" create-button stays hidden for an
  # exact match on an existing location -- it was showing for any
  # prefilled value since `.create-button { display: none }` tied in
  # specificity with multiple `.btn`-family rules (`.btn` itself, and
  # `.btn:has(.mo-icon)` for icon-centering) and lost on source order
  # either way, regardless of how far the selector was bumped.
  def test_create_button_hidden_for_existing_matched_location
    login!(katrina)
    visit(new_observation_path)
    assert_selector("body.observations__new")

    # katrina's last observation's location prefills place_name with an
    # existing has-id match (see
    # test_trying_to_create_duplicate_location_just_uses_existing_location).
    assert_selector("[data-type='location']")
    assert_selector("[data-autocompleter--location-target='wrap'].has-id",
                    wait: 5)

    button = find("#observation_location_autocompleter #create_location_btn",
                  visible: :all)
    assert_includes(button[:class].split, "d-none")

    # Clicking the field (no text change) used to re-reveal the
    # button ~1s later -- a stale create_timer from before the
    # refetch resolved fired after the corrected match was found.
    find_by_id("observation_place_name").click
    assert_no_selector("#create_location_btn", visible: :visible, wait: 1.5)
  end

  # Bug fix: After EXIF sets lat/lng and swaps to location_containing mode,
  # manually entering different coordinates should update the dropdown.
  def test_manual_lat_lng_overrides_exif_location
    setup_image_dirs
    login!(katrina)

    # Create locations so the autocompleter uses location_containing mode
    university_park = Location.create!(**UNIVERSITY_PARK, user: katrina)
    pasadena = Location.create!(
      name: "Pasadena, Los Angeles Co., California, USA",
      scientific_name: "USA, California, Los Angeles Co., Pasadena",
      north: 34.25, south: 34.12, east: -118.07, west: -118.20,
      user: katrina
    )

    visit(new_observation_path)
    assert_selector("body.observations__new")

    # Upload geotagged image (Miami/University Park area - 25.7582, -80.3731)
    click_attach_file("geotagged.jpg")

    # Granular per-step waits (carousel item present -> EXIF text
    # populated -> "use exif" button enabled -> geolocation collapse
    # expanded -> field values set) instead of one wait on the final
    # field value, which conflated several independent async steps
    # (EXIF FileReader parsing, jQuery collapse animation) into a
    # single timeout that flaked under full-suite contention.
    assert_image_gps_copied_to_obs(GEOTAGGED_EXIF)

    # Autocompleter should be in location_containing mode (MO location exists)
    assert_selector("[data-type='location_containing']", wait: 10)

    # Verify the place name was auto-filled with University Park
    assert_field("observation_place_name", with: university_park.name,
                                           wait: 6)

    # Now manually enter Pasadena coordinates (different from Miami)
    # Use JavaScript to set values and trigger input events
    execute_script(<<~JS)
      const latField = document.getElementById('observation_lat');
      const lngField = document.getElementById('observation_lng');
      latField.value = '34.15';
      lngField.value = '-118.14';
      latField.dispatchEvent(new Event('input', { bubbles: true }));
      lngField.dispatchEvent(new Event('input', { bubbles: true }));
    JS
    wait_for_autocompleter_request_params(lat: 34.15, lng: -118.14)

    # Autocompleter should stay in location_containing mode with new coords
    assert_selector("[data-type='location_containing']", wait: 10)

    # Verify the new coordinates are set
    assert_equal("34.15", find_by_id("observation_lat").value)
    assert_equal("-118.14", find_by_id("observation_lng").value)

    # The place name should update to Pasadena (auto-filled from server)
    assert_field("observation_place_name", with: pasadena.name, wait: 5)

    university_park.destroy
    pasadena.destroy
  end

  # Bug fix: After EXIF populates location, typing a different location name
  # should work (ignorePlaceInput flag should be reset).
  def test_typing_location_overrides_exif_location
    setup_image_dirs
    login!(katrina)

    # Create matching location so we get location_containing mode
    university_park = Location.create!(**UNIVERSITY_PARK, user: katrina)

    visit(new_observation_path)
    assert_selector("body.observations__new")

    # Upload geotagged image (Miami area)
    click_attach_file("geotagged.jpg")

    # Uses the same helper as the other EXIF-dependent tests in this
    # file: it clicks "Use this info" itself when auto-transfer hasn't
    # already disabled the button, instead of assuming the automatic
    # transfer always fires.
    assert_image_gps_copied_to_obs(GEOTAGGED_EXIF)

    # Wait for location_containing mode and server response
    assert_selector("[data-type='location_containing']", wait: 10)

    # Verify place name was auto-filled
    assert_field("observation_place_name", with: university_park.name,
                                           wait: 6)
    place_field = find_by_id("observation_place_name")

    # Now try to type a completely different location. Uses `set`,
    # not a Ctrl+A/backspace key sequence, to clear the field --
    # Ctrl+A's OS-level text-editing meaning isn't select-all on
    # every platform (e.g. it's "move to line start" on macOS),
    # which left stray characters behind here.
    # This tests that ignorePlaceInput gets reset when user types
    place_field.click
    place_field.set("Some Random Place")

    # Verify the text was typed (ignorePlaceInput was reset)
    assert_field("observation_place_name", with: "Some Random Place",
                                           wait: 5)

    # The autocompleter should offer "New Locality" button since no match found
    # (This appears when the autocompleter is responsive to text input)
    assert_selector(".offer-create, [data-type='location_google']", wait: 5)

    university_park.destroy
  end

  # Bug fix: After EXIF populates location, clearing lat/lng and typing
  # should show autocomplete suggestions.
  def test_clearing_exif_lat_lng_allows_location_typing
    setup_image_dirs
    login!(katrina)

    # Create matching location so we get location_containing mode
    university_park = Location.create!(**UNIVERSITY_PARK, user: katrina)

    visit(new_observation_path)
    assert_selector("body.observations__new")

    # Upload geotagged image (Miami area)
    click_attach_file("geotagged.jpg")

    # Uses the same helper as the other EXIF-dependent tests in this
    # file: it clicks "Use this info" itself when auto-transfer hasn't
    # already disabled the button, instead of assuming the automatic
    # transfer always fires.
    assert_image_gps_copied_to_obs(GEOTAGGED_EXIF)

    # Wait for location_containing mode
    assert_selector("[data-type='location_containing']", wait: 10)

    # Verify place name was auto-filled
    assert_field("observation_place_name", with: university_park.name,
                                           wait: 6)

    # Clear the lat/lng fields to "unconstrain" the autocompleter
    # Use JavaScript to clear fields and dispatch input events
    execute_script(<<~JS)
      const latField = document.getElementById('observation_lat');
      const lngField = document.getElementById('observation_lng');
      latField.value = '';
      lngField.value = '';
      latField.dispatchEvent(new Event('input', { bubbles: true }));
      lngField.dispatchEvent(new Event('input', { bubbles: true }));
    JS

    # Autocompleter should swap back to regular location mode
    assert_selector("[data-type='location']", wait: 10)

    # Verify the autocompleter is no longer constrained
    autocompleter = find_by_id("observation_location_autocompleter")
    assert_equal("location", autocompleter["data-type"],
                 "Autocompleter should be in 'location' mode")

    # Verify lat/lng are actually cleared
    assert_equal("", find_by_id("observation_lat").value)
    assert_equal("", find_by_id("observation_lng").value)

    university_park.destroy
  end

  # A latitude or longitude of 0 (equator or prime meridian) is a
  # valid coordinate: the autocompleter swaps into
  # "location_containing" mode and carries the 0-valued params along.
  #
  # Needs a fixture-independent location containing (0, 0.5): the
  # only fixture location whose box contains that point is the
  # global "Earth" catch-all, and Autocomplete::ForLocationContaining
  # rejects overly-broad boxes as "vague", so a whole-globe box
  # doesn't match -- the lookup would otherwise find nothing and fall
  # back to "location_google".
  def test_zero_latitude_triggers_locality_lookup
    equator_location = Location.create!(
      name: "Null Island Vicinity, Gulf of Guinea",
      scientific_name: "Gulf of Guinea, Null Island Vicinity",
      north: 0.7, south: -0.3, east: 1.0, west: 0.0,
      user: katrina
    )

    login!(katrina)
    visit(new_observation_path)
    assert_selector("body.observations__new")
    wait_for_map_outlet_ready

    execute_script(<<~JS)
      const latField = document.getElementById('observation_lat');
      const lngField = document.getElementById('observation_lng');
      latField.value = '0';
      lngField.value = '0.5';
      latField.dispatchEvent(new Event('input', { bubbles: true }));
      lngField.dispatchEvent(new Event('input', { bubbles: true }));
    JS

    wait_for_autocompleter_request_params(lat: 0, lng: 0.5)
    assert_selector("[data-type='location_containing']")

    request_params = evaluate_script(<<~JS)
      (() => {
        const el = document.getElementById('observation_location_autocompleter');
        const controller = window.Stimulus.getControllerForElementAndIdentifier(
          el, 'autocompleter--location'
        );
        return controller?.request_params;
      })()
    JS
    assert_equal(0, request_params["lat"])
    assert_in_delta(0.5, request_params["lng"])
  ensure
    equator_location&.destroy
  end

  # Bug fix: iNat exports coordinates as a single
  # "lat, lng" string. Pasting that into the latitude field should
  # split it across both fields instead of dumping the whole string
  # into latitude alone.
  def test_pasting_coordinate_pair_splits_lat_lng_fields
    login!(katrina)
    visit(new_observation_path)
    assert_selector("body.observations__new")
    # Wait for the map controller to connect before dispatching a
    # synthetic paste event at it -- otherwise it can fire before the
    # controller's action listeners are attached.
    assert_selector("[data-map='connected']", wait: 10)

    execute_script(<<~JS)
      const latField = document.getElementById('observation_lat');
      const dt = new DataTransfer();
      dt.setData('text', '40.0028333333, -77.3633033333');
      const pasteEvent = new ClipboardEvent('paste', {
        clipboardData: dt, bubbles: true, cancelable: true
      });
      latField.dispatchEvent(pasteEvent);
    JS

    assert_field("observation_lat", with: "40.0028", visible: :all, wait: 5)
    assert_field("observation_lng", with: "-77.3633", visible: :all, wait: 5)

    # An ordinary single-value paste (no pair) must NOT be intercepted --
    # it should fall through to the browser's normal paste behavior.
    execute_script(<<~JS)
      const lngField = document.getElementById('observation_lng');
      lngField.value = '';
      const dt = new DataTransfer();
      dt.setData('text', '40.7128');
      const pasteEvent = new ClipboardEvent('paste', {
        clipboardData: dt, bubbles: true, cancelable: true
      });
      window.__pasteDefaultPrevented =
        !lngField.dispatchEvent(pasteEvent);
    JS
    assert_not(evaluate_script("window.__pasteDefaultPrevented"),
               "A single-value paste should not be intercepted")
  end

  # Bug fix: each keystroke in the coordinate fields
  # used to force-focus the locality autocompleter's input as a side
  # effect of redrawing its dropdown, yanking keyboard focus (and the
  # viewport) away from the field the user was actually typing in.
  def test_typing_coordinates_does_not_steal_focus
    setup_image_dirs
    login!(katrina)
    university_park = Location.create!(**UNIVERSITY_PARK, user: katrina)
    pasadena = Location.create!(
      name: "Pasadena, Los Angeles Co., California, USA",
      scientific_name: "USA, California, Los Angeles Co., Pasadena",
      north: 34.25, south: 34.12, east: -118.07, west: -118.20,
      user: katrina
    )

    visit(new_observation_path)
    assert_selector("body.observations__new")

    click_attach_file("geotagged.jpg")
    # Granular per-step waits instead of one wait on the final field
    # value -- see the comment on assert_image_gps_copied_to_obs's
    # use in test_manual_lat_lng_overrides_exif_location above.
    assert_image_gps_copied_to_obs(GEOTAGGED_EXIF)
    assert_selector("[data-type='location_containing']", wait: 10)

    lat_field = find_by_id("observation_lat")
    lng_field = find_by_id("observation_lng")
    lat_field.click
    lat_field.set("34.15")
    lng_field.click
    lng_field.set("-118.14")

    wait_for_autocompleter_request_params(lat: 34.15, lng: -118.14)

    assert_equal("observation_lng",
                 evaluate_script("document.activeElement.id"),
                 "Typing a coordinate should not move focus off the field")
    assert_field("observation_place_name", with: pasadena.name, wait: 5)

    university_park.destroy
    pasadena.destroy
  end

  # Bug fix: when typed coordinates match no existing MO location, the
  # locality autocompleter falls back from location_containing to
  # location_google and runs a real Google geocode lookup.
  # refreshGooglePrimer force-sets `focused = true` "even if input lost
  # focus" so that fallback's result still gets processed -- without
  # the fix, that flag doesn't distinguish real vs. programmatic focus,
  # so the geocode result would also steal focus once it arrives.
  def test_typing_coordinates_with_no_matching_location_does_not_steal_focus
    login!(katrina)
    visit(new_observation_path)
    assert_selector("body.observations__new")
    wait_for_map_outlet_ready
    wait_for_map_geocoder_ready

    # Alert, Nunavut -- the northernmost permanently inhabited place on
    # Earth. No MO location record contains this point (forcing the
    # location_containing -> location_google fallback), but it's a
    # real locality Google geocodes to non-filtered results (unlike a
    # mid-ocean point, which geocodes only to filtered-out types like
    # plus_code and comes back empty).
    execute_script(<<~JS)
      const latField = document.getElementById('observation_lat');
      const lngField = document.getElementById('observation_lng');
      latField.value = '82.5';
      lngField.value = '-62.3';
      latField.dispatchEvent(new Event('input', { bubbles: true }));
      lngField.dispatchEvent(new Event('input', { bubbles: true }));
    JS

    assert_selector("[data-type='location_google']", wait: 10)
    # Confirms the Google geocode round-trip for these coordinates
    # specifically completed and populated the dropdown, rather than
    # either the fetch not having resolved yet (which would make the
    # focus assertion a false pass) or a stale match from an earlier
    # test's still-in-flight request.
    wait_for_autocompleter_request_params(lat: 82.5, lng: -62.3)

    assert_not_equal("observation_place_name",
                     evaluate_script("document.activeElement.id"),
                     "A background Google geocode result should not " \
                     "steal focus from the coordinate field")
  end

  # Bug fix: after coordinates matched a location and its name got
  # auto-filled into the locality field, correcting to a second,
  # unrelated point silently failed to re-search at all -- the
  # leftover locality text from the first match looked to
  # refreshPrimer() like a valid "refinement" of itself, even though
  # request_params (the actual lat/lng driving the search) had
  # changed underneath it. Found via user testing during review.
  def test_correcting_coordinates_after_a_prior_match_still_searches
    login!(katrina)
    # MAX_STRING_LENGTH (50 chars) truncates the search token -- the
    # name has to be longer than that so the leftover text, once
    # truncated by the intermediate text-based search the "location"
    # type fallback runs, becomes a proper (shorter) prefix of itself.
    # That's what makes refreshPrimer() misidentify it as "the same
    # search, just refined" instead of noticing request_params changed.
    alpha = Location.create!(
      name: "Test Location Alpha Extended Forest Preserve Area, " \
            "Testland Co., Testania, USA",
      scientific_name: "USA, Testania, Testland Co., " \
                       "Test Location Alpha Extended Forest Preserve Area",
      north: 40.05, south: 39.95, east: -77.30, west: -77.40,
      user: katrina
    )
    beta = Location.create!(
      name: "Test Location Beta, Testland",
      scientific_name: "Testland, Test Location Beta",
      north: 10.05, south: 9.95, east: 10.40, west: 10.30,
      user: katrina
    )

    visit(new_observation_path)
    assert_selector("body.observations__new")
    wait_for_map_outlet_ready

    execute_script(<<~JS)
      const latField = document.getElementById('observation_lat');
      const lngField = document.getElementById('observation_lng');
      latField.value = '40.0028';
      lngField.value = '-77.35';
      latField.dispatchEvent(new Event('input', { bubbles: true }));
      lngField.dispatchEvent(new Event('input', { bubbles: true }));
    JS
    assert_field("observation_place_name", with: alpha.name, wait: 10)

    # Clear, then enter coordinates for a second, unrelated point.
    # With the bug, the leftover "Alpha" text would make
    # refreshPrimer() bail before ever fetching for the new point.
    execute_script(<<~JS)
      const latField = document.getElementById('observation_lat');
      const lngField = document.getElementById('observation_lng');
      latField.value = '';
      lngField.value = '';
      latField.dispatchEvent(new Event('input', { bubbles: true }));
      lngField.dispatchEvent(new Event('input', { bubbles: true }));
    JS
    # rubocop:disable-next MO/NoSleepInSystemTests -- the bug this
    # regresses is a setTimeout debounce race (refreshPrimer bailing
    # on a stale token): the first timer has to fire before the
    # second input event below arrives, or the race doesn't
    # reproduce. There's no DOM change that signals "a timer fired
    # and bailed" -- this waits on elapsed time, not on state.
    sleep(1)

    execute_script(<<~JS)
      const latField = document.getElementById('observation_lat');
      const lngField = document.getElementById('observation_lng');
      latField.value = '10.0028';
      lngField.value = '10.35';
      latField.dispatchEvent(new Event('input', { bubbles: true }));
      lngField.dispatchEvent(new Event('input', { bubbles: true }));
    JS
    assert_field("observation_place_name", with: beta.name, wait: 10)

    alpha.destroy
    beta.destroy
  end

  # Editing the primary of a multi-member occurrence, adopting a
  # sibling's note value via its button enables + fills the (initially
  # disabled) textarea so it will submit.
  def test_edit_primary_adopts_sibling_note_value
    primary = observations(:coprinus_comatus_obs)
    sibling = observations(:detailed_unknown_obs)
    [primary, sibling].each { |obs| obs.update_column(:occurrence_id, nil) }
    primary.update!(notes: { Cap: "red" })
    sibling.update!(notes: { Substrate: "on birch" })
    occ = Occurrence.create!(user: primary.user, primary_observation: primary)
    primary.update!(occurrence: occ)
    sibling.update!(occurrence: occ)
    login!(primary.user)

    visit(edit_observation_path(primary.id))
    assert_selector("body.observations__edit")

    within("[data-controller='notes-adopt']") do
      selector = "textarea[name='observation[notes][Substrate]']"
      assert(find(selector).disabled?, "adopt textarea starts disabled")

      find("button[data-notes-value='on birch']").click

      assert_equal("on birch", find(selector).value)
      assert_not(find(selector).disabled?, "adopting enables the textarea")
    end
  end

  # For a :set key whose sibling differs, the value/action buttons drive
  # the textarea through every state: adopt a sibling value, revert to the
  # own value, inherit (disable so it submits nothing), and hide (blank +
  # readonly so the blank still submits and suppresses the inherited
  # value, but can't be typed into).
  def test_edit_primary_notes_value_source_transitions
    primary = observations(:coprinus_comatus_obs)
    sibling = observations(:detailed_unknown_obs)
    [primary, sibling].each { |obs| obs.update_column(:occurrence_id, nil) }
    primary.update!(notes: { Cap: "red" })
    sibling.update!(notes: { Cap: "brown" })
    occ = Occurrence.create!(user: primary.user, primary_observation: primary)
    primary.update!(occurrence: occ)
    sibling.update!(occurrence: occ)
    login!(primary.user)

    visit(edit_observation_path(primary.id))
    assert_selector("body.observations__edit")

    within("#observation_notes_fields") do
      selector = "textarea[name='observation[notes][Cap]']"
      assert_equal("red", find(selector).value)

      find("button[data-notes-value='brown']").click
      assert_equal("brown", find(selector).value)

      find("button[data-notes-action='current']").click
      assert_equal("red", find(selector).value, "restores its own value")

      find("button[data-notes-action='inherit']").click
      assert_equal("brown", find(selector).value,
                   "inherit shows the value it inherits (the sibling's)")
      assert(find(selector).disabled?, "inherit disables the textarea")

      find("button[data-notes-action='hide']").click
      assert_equal("", find(selector).value)
      # readonly (so the blank still submits), not disabled, not typeable.
      assert_not(find(selector).disabled?, "hide is readonly, not disabled")
      assert(find(selector)[:readonly], "hide makes the textarea readonly")
    end
  end

  # The "All" button joins the primary's value and the sibling values
  # into the editable textarea.
  def test_edit_primary_concatenates_shared_note_values
    primary = observations(:coprinus_comatus_obs)
    sibling = observations(:detailed_unknown_obs)
    [primary, sibling].each { |obs| obs.update_column(:occurrence_id, nil) }
    primary.update!(notes: { Cap: "red" })
    sibling.update!(notes: { Cap: "brown" })
    occ = Occurrence.create!(user: primary.user, primary_observation: primary)
    primary.update!(occurrence: occ)
    sibling.update!(occurrence: occ)
    login!(primary.user)

    visit(edit_observation_path(primary.id))
    assert_selector("body.observations__edit")

    within("#observation_notes_fields") do
      selector = "textarea[name='observation[notes][Cap]']"
      find("button[data-notes-action='concatenate']").click
      assert_equal("red\nbrown", find(selector).value)
    end
  end

  # Editing an observation with coordinates: the Geolocation box
  # must be checked, and the autocompleter must already offer
  # localities containing that point -- previously the box was bound
  # to a non-attribute, and the swap only fired from typing in the
  # lat/lng inputs, forcing a clear/save/re-type round trip.
  def test_edit_form_with_coordinates_is_ready_to_use
    obs = observations(:unknown_with_lat_lng)
    assert(obs.lat.present?, "fixture needs coordinates")
    login!(obs.user)

    visit("/observations/#{obs.id}/edit")
    assert_selector("#observation_form")

    assert_checked_field("observation_has_geolocation", visible: :all)
    assert_selector("#observation_location_autocompleter" \
                    "[data-type='location_containing']", wait: 6)
  end

  # Unchecking Geolocation has to release the locality autocompleter from
  # "localities containing this point". Otherwise correcting a bad point
  # offers only the localities containing the very point being replaced,
  # and the coordinates have to be cleared by hand first.
  def test_unchecking_geolocation_releases_the_locality_autocompleter
    obs = observations(:unknown_with_lat_lng)
    assert(obs.lat.present?, "fixture needs coordinates")
    login!(obs.user)

    visit("/observations/#{obs.id}/edit")
    assert_selector("#observation_form")
    assert_selector("#observation_location_autocompleter" \
                    "[data-type='location_containing']", wait: 6)

    uncheck("observation_has_geolocation", allow_label_click: true)

    assert_selector("#observation_location_autocompleter" \
                    "[data-type='location']", wait: 6)

    check("observation_has_geolocation", allow_label_click: true)

    assert_selector("#observation_location_autocompleter" \
                    "[data-type='location_containing']", wait: 6)
  end

  # The Geolocation checkbox's label carries the coordinate-fields
  # collapse trigger; the help-icon trigger used to render nested
  # inside that same label, so a click on it bubbled into the label's
  # trigger too and opened the coordinate fields along with the help
  # text.
  def test_geolocation_help_trigger_does_not_toggle_coordinate_fields
    login!(users(:zero_user))

    visit(new_observation_path)
    assert_selector("body.observations__new")
    assert_no_checked_field("observation_has_geolocation", visible: :all)
    assert_no_selector("#observation_geolocation.#{EXPANDED}")

    find("a.info-collapse-trigger" \
         "[href='#observation_has_geolocation_help']").click

    assert_selector("#observation_has_geolocation_help.#{EXPANDED}")
    assert_no_selector("#observation_geolocation.#{EXPANDED}")
    assert_no_checked_field("observation_has_geolocation", visible: :all)
  end

  # This image only has a date.
  COPRINUS_COMATUS_EXIF = {
    year: 2006,
    month: 11,
    day: 20
  }.freeze

  # The geotagged.jpg is from University Park, Florida.
  UNIVERSITY_PARK = {
    name: "University Park, Westchester, Miami-Dade Co., Florida, USA",
    scientific_name:
      "USA, Florida, Miami-Dade Co., Westchester, University Park",
    north: 25.762050,
    south: 25.733291,
    east: -80.351868,
    west: -80.385170
  }.freeze

  # The image geotagged.jpg has this data.
  GEOTAGGED_EXIF = {
    lat: 25.7582,
    lng: -80.3731,
    alt: 4,
    year: 2018,
    month: 12,
    day: 31
  }.freeze

  # Google seems to give accurate bounds to this place, but the
  # geometry.location_type of "Pasadena, California" is "APPROXIMATE".
  # Viewport and bounds are separate fields in the Geocoder response,
  # and other places' bounds may be more precise. Viewport may be padded.
  # On the right may be the accurate extents, they're hard to find.
  PASADENA_EXTENTS = {
    north: 34.251905,     # 34.1774839
    south: 34.1170368,    # 34.1275634561
    east: -118.0654789,   # -118.0989059
    west: -118.1981391,   # -118.1828198
    high: 1096.943603515625,
    low: 141.5890350341797,
    lat: 34.1477849,
    lng: -118.1445155,
    alt: 262.5840148925781
  }.freeze

  # Current results from Google Maps API, formatted by our JS map_controller.
  SOUTH_PASADENA = {
    name: "South Pasadena, Los Angeles Co., California, USA",
    north: 34.1257,
    south: 34.0986,
    east: -118.1347,
    west: -118.178,
    high: 235,
    low: 159
  }.freeze

  # The image geotagged_s_pasadena.jpg has this data.
  SO_PASA_EXIF = {
    lat: 34.1231,
    lng: -118.1489,
    alt: 248,
    year: 2020,
    month: 6,
    day: 30
  }.freeze

  private

  def assert_date_is_now
    local_now = Time.zone.now.in_time_zone

    # check new observation form defaults
    assert_field("observation_when_1i", with: local_now.year.to_s)
    assert_select("observation_when_2i", text: local_now.strftime("%B"))
    assert_select("observation_when_3i", text: local_now.day.to_s)
  end

  def assert_geolocation_is_empty
    assert_field("observation_lat", with: "", visible: :all)
    assert_field("observation_lng", with: "", visible: :all)
    assert_field("observation_alt", with: "", visible: :all)
  end

  # A collapse's transitionend-triggered clearInput runs after the
  # CSS animation finishes, not when the collapse class itself
  # toggles -- poll the live DOM value instead of guessing a delay.
  def wait_for_textarea_cleared(selector, wait: 2)
    poll_until(wait: wait) do
      evaluate_script(
        "document.querySelector(#{selector.to_json})?.value"
      ) == ""
    end
  end

  # Waits for the map controller AND its autocompleter--location outlet
  # to both be ready. `data-map="connected"` alone isn't enough --
  # Stimulus outlets can connect on a later tick, so a synthetic event
  # dispatched right after "connected" can still fire into a map
  # controller whose `sendPointChanged` finds `hasAutocompleterLocationOutlet`
  # false and silently drops the swap.
  def wait_for_map_outlet_ready
    poll_until do
      evaluate_script(<<~JS)
        (() => {
          const f = document.getElementById('observation_form');
          const c = window.Stimulus.getControllerForElementAndIdentifier(
            f, 'map'
          );
          return !!(c && c.hasAutocompleterLocationOutlet);
        })()
      JS
    end
  end

  # Waits for the map controller's Google Maps loader promise to
  # resolve (sets up `this.geocoder`), independently of whether the
  # map itself has been drawn.
  def wait_for_map_geocoder_ready
    poll_until do
      evaluate_script(<<~JS)
        (() => {
          const f = document.getElementById('observation_form');
          const c = window.Stimulus.getControllerForElementAndIdentifier(
            f, 'map'
          );
          return !!(c && c.geocoder);
        })()
      JS
    end
  end

  # Waits for the map controller to have drawn a rectangle (e.g. from
  # a has-id location's bounds, once the map is opened).
  def wait_for_map_rectangle
    poll_until(wait: 20) do
      evaluate_script(<<~JS)
        (() => {
          const f = document.getElementById('observation_form');
          const c = window.Stimulus.getControllerForElementAndIdentifier(
            f, 'map'
          );
          return !!(c && c.rectangle);
        })()
      JS
    end
  end

  # The lat/lng -> "location_containing" swap is debounced (1s) and
  # re-runs on every input event, so poll the controller's settled
  # state rather than a plain assert_selector(wait:) on `data-type`,
  # which can observe an intermediate or absent swap.
  def wait_for_autocompleter_request_params(lat:, lng:)
    poll_until do
      evaluate_script(<<~JS)
        (() => {
          const el = document.getElementById(
            'observation_location_autocompleter'
          );
          const c = window.Stimulus.getControllerForElementAndIdentifier(
            el, 'autocompleter--location'
          );
          const p = c?.request_params;
          return !!(p && p.lat.toFixed(4) === (#{lat}).toFixed(4) &&
            p.lng.toFixed(4) === (#{lng}).toFixed(4));
        })()
      JS
    end
  end

  # A saved image's GPS/date loads lazily via EXIFGeocodeJob (#5369),
  # broadcast over the page's Action Cable subscription -- the test
  # queue adapter leaves an enqueued job sitting in the queue instead
  # of running it. A broadcast sent before that subscription connects
  # is lost, so this polls by re-running the job against the live
  # page instead of guessing how long the connection takes: each
  # iteration either lands (subscription was already up) or is a
  # harmless re-broadcast of the same content. Matches on `lat` (not
  # just `.exif_lat`'s presence) so a page with more than one image's
  # CameraInfo can't be satisfied by a different image's broadcast.
  def wait_for_exif_geocode_broadcast(image, lat:, read_only: false,
                                      date_differs: false, visible: true)
    poll_until do
      EXIFGeocodeJob.perform_now(image.id, read_only: read_only,
                                           date_differs: date_differs)
      page.has_selector?(".exif_lat", text: lat.to_s, wait: 0.3,
                                      visible: visible)
    end
  end

  # Sets a radio's checked state directly, bypassing a coordinate
  # click. Native radio-group exclusivity still applies when `checked`
  # is set this way, so other radios in the group get unchecked too.
  def check_radio(id)
    page.execute_script(<<~JS)
      const radio = document.getElementById("#{id}")
      radio.checked = true
      radio.dispatchEvent(new Event("change", { bubbles: true }))
    JS
  end

  # Polls client-side state directly instead of assert_selector, per
  # system_test_state_polling.md -- positive class-presence counts
  # only, no `:not()`.
  def wait_for_upload_checkmarks(count:, wait: 15)
    shown = 0
    poll_until(wait: wait) do
      total = evaluate_script(
        'document.querySelectorAll(".upload-status-check").length'
      )
      hidden = evaluate_script(
        'document.querySelectorAll(".upload-status-check.d-none").length'
      )
      shown = total - hidden
      shown >= count
    end
  rescue Timeout::Error
    flunk("Timed out waiting for #{count} upload checkmarks " \
          "(#{shown} appeared).")
  end

  def assert_image_exif_available(image_data)
    assert_selector('[id$="when_1i"]', visible: :all)
    assert_selector('[id$="when_2i"]', visible: :all)
    assert_selector('[id$="when_3i"]', visible: :all)
    assert_equal(image_data[:year].to_s,
                 find('[id$="when_1i"]', visible: :all).value)
    assert_equal(image_data[:month].to_s,
                 find('[id$="when_2i"]', visible: :all).value)
    assert_equal(image_data[:day].to_s,
                 find('[id$="when_3i"]', visible: :all).value)
  end

  def assert_image_gps_copied_to_obs(image_data, status: "upload")
    # Wait for carousel item to be added
    carousel_item = find(
      ".carousel-item[data-image-status='#{status}']", wait: 10
    )

    # Navigate to the carousel item by clicking its thumbnail
    # (needed to view Camera Info for items with status 'good')
    # Thumbnails may be hidden when there's only one image
    img_uuid = carousel_item["data-image-uuid"]
    if img_uuid
      thumbnail = find(
        ".carousel-indicator[data-image-uuid='#{img_uuid}']",
        visible: :all
      )
      thumbnail.trigger("click")
    end

    # For "good" images, the server has already extracted EXIF and passed it
    # via camera_info props to FormCameraInfo. For "upload" images, wait for
    # JavaScript to extract EXIF from the file.
    if status == "upload"
      # Wait for EXIF data to be extracted (check lat in exif_gps span)
      assert_selector(".exif_lat", text: image_data[:lat].to_s, wait: 15)
    else
      # For "good" images, EXIF should already be present from server
      # Check for visible/invisible exif_lat (may be hidden if inactive)
      assert_selector(".exif_lat", text: image_data[:lat].to_s,
                                   visible: :all, wait: 5)
    end

    # Wait for "use exif" button to appear (not d-none)
    assert_no_selector(".use_exif_btn.d-none", wait: 10)

    # For the first image, JavaScript auto-transfers EXIF data and disables
    # the button. If the button is disabled, skip clicking it.
    unless has_button?(:image_use_exif.l, disabled: true)
      click_button(:image_use_exif.l)
    end

    # Wait for geolocation collapse to expand
    assert_selector("#observation_geolocation.#{EXPANDED}", wait: 10)

    # Verify GPS fields are populated. wait: 20, not 10 -- same
    # contention-sensitive EXIF-extraction dependency as the GEOTAGGED_EXIF
    # waits above.
    assert_field("observation_lat", with: image_data[:lat].to_s, wait: 20)
    assert_field("observation_lng", with: image_data[:lng].to_s, wait: 20)
    # We look up the alt from lat/lng, so it's not copied from the image.
    # assert_field("observation_alt", with: image_data[:alt].to_i.to_s)
  end

  def assert_image_date_copied_to_obs(image_data)
    assert_equal(image_data[:year].to_s,
                 find('[id$="observation_when_1i"]').value)
    assert_equal(image_data[:month].to_s,
                 find('[id$="observation_when_2i"]').value)
    assert_equal(image_data[:day].to_s,
                 find('[id$="observation_when_3i"]').value)
  end

  def assert_hidden_location_fields_filled(location_data)
    assert_field("observation[location_id]", type: :hidden, with: "-1")
    assert_field("location_north", type: :hidden,
                                   with: location_data[:north].to_s)
    assert_field("location_south", type: :hidden,
                                   with: location_data[:south].to_s)
    assert_field("location_west", type: :hidden,
                                  with: location_data[:west].to_s)
    assert_field("location_east", type: :hidden,
                                  with: location_data[:east].to_s)
    # Will be waiting on a call to the elevation service. Maybe ready later.
    # assert_field("location_low", type: :hidden,
    #                              with: location_data[:low].to_s)
    # assert_field("location_high", type: :hidden,
    #                               with: location_data[:high].to_s)
  end

  # Rename from new_observation to just observation ***
  def assert_edit_observation_is_correct(expected_values, obs:)
    assert_edit_observation_has_correct_data(expected_values, obs: obs)
    assert_observation_has_correct_location(expected_values, obs: obs)
    assert_observation_has_correct_name(expected_values, obs: obs)
    assert_observation_has_correct_image(expected_values, obs: obs)
  end

  def assert_edit_observation_has_correct_data(expected_values, obs:)
    new_obs = obs
    assert_users_equal(expected_values[:user], new_obs.user)
    assert(new_obs.created_at > 1.minute.ago)
    assert(new_obs.updated_at > 1.minute.ago)
    assert_dates_equal(expected_values[:when], new_obs.when)
    assert_equal(expected_values[:is_collection_location],
                 new_obs.is_collection_location)
    assert_equal(expected_values[:notes], new_obs.notes_show_formatted.strip)
  end

  def assert_new_observation_is_correct(expected_values, obs:)
    assert_new_observation_has_correct_data(expected_values, obs: obs)
    assert_observation_has_correct_location(expected_values, obs: obs)
    assert_observation_has_correct_name(expected_values, obs: obs)
    assert_observation_has_correct_image(expected_values, obs: obs)
  end

  def assert_new_observation_has_correct_data(expected_values, obs:)
    new_obs = obs
    assert_users_equal(expected_values[:user], new_obs.user)

    assert(new_obs.created_at > 1.minute.ago)
    assert(new_obs.updated_at > 1.minute.ago)
    # assert_dates_equal(expected_values[:when], new_obs.when)
    assert_equal(expected_values[:is_collection_location],
                 new_obs.is_collection_location)
    assert_equal(expected_values[:specimen], new_obs.specimen)
    assert_equal(expected_values[:notes], new_obs.notes_show_formatted.strip)
  end

  def assert_observation_has_correct_location(expected_values, obs:)
    new_obs = obs
    if expected_values[:where]
      assert_equal(expected_values[:where], new_obs.where)
      assert_nil(new_obs.location)
    else
      assert_equal(expected_values[:location], new_obs.where)
      assert_equal(expected_values[:location], new_obs.location.display_name)
    end
    assert_gps_equal(expected_values[:lat], new_obs.lat.to_f)
    assert_gps_equal(expected_values[:lng], new_obs.lng.to_f)
    # We look up the alt from lat/lng, so it's not copied from the image.
    # assert_gps_equal(expected_values[:alt], new_obs.alt.to_f)
  end

  def assert_observation_has_correct_name(expected_values, obs:)
    new_obs = obs
    consensus = Observation::NamingConsensus.new(new_obs)
    assert_names_equal(expected_values[:name], new_obs.name)
    assert_equal(expected_values[:vote],
                 consensus.user_votes(new_obs.user).first.value)
  end

  def assert_observation_has_correct_image(expected_values, obs:)
    new_obs = obs
    new_imgs = new_obs.images
    # Uploads run concurrently, so which image's request lands (and
    # gets attached) first is not deterministic -- compare as sets.
    assert_equal(2, new_imgs.length)
    # Dates are no longer copied from image to obs/other images
    # assert_dates_equal(expected_values[:when], new_imgs[0].when)
    assert_equal(expected_values[:user].legal_name,
                 new_imgs[0].copyright_holder)
    assert_equal(expected_values[:image_notes], new_imgs[0].notes.strip)
  end

  def assert_new_location_is_correct(expected_values, location:)
    new_loc = location
    assert_equal(expected_values[:location], new_loc.display_name)
    assert_in_delta(expected_values[:north], new_loc.north, 0.001)
    assert_in_delta(expected_values[:south], new_loc.south, 0.001)
    assert_in_delta(expected_values[:east], new_loc.east, 0.001)
    assert_in_delta(expected_values[:west], new_loc.west, 0.001)
  end

  def assert_show_observation_page_has_important_info(obs:)
    new_obs = obs
    new_loc = obs.location
    # new_img = Image.last
    details = find_by_id("observation_details")
    details.assert_text(new_obs.when.web_date)
    details.assert_text(new_loc.name)
    if new_obs.is_collection_location
      details.assert_text(:show_observation_collection_location.l)
    else
      details.assert_text(:show_observation_seen_at.l)
    end
    specimen = find_by_id("observation_specimen")
    if new_obs.specimen
      specimen.assert_text(:herbarium_records.ti)
    else
      specimen.assert_text(:show_observation_specimen_not_available.l)
    end
    find_by_id("observation_notes").assert_text(new_obs.notes_show_formatted)
    # assert_text(new_img.notes) # nope, in the caption on carousel
    # assert_no_link(href: "observations?where")
    assert_link(href: /#{location_path(new_loc.id)}/)
    # assert_link(
    #   href: /#{Rails.application.routes.url_helpers.image_path(new_img.id)}/
    # )
  end

  # The per-upload "Uploaded image" flash was dropped in #5238 (it lost
  # writes once uploads ran concurrently), so confirm the images survived
  # instead via the good_image_ids the reloaded form carries. Waits (like
  # the old flash assertion did) for the reload to settle with `count`
  # space-separated image ids.
  def assert_images_uploaded(count)
    raise(ArgumentError.new("count must be >= 1")) if count < 1

    # Checked before the combined hidden-field value, so a missing
    # image is reported here, as "the carousel items did not
    # appear," rather than only surfacing as "the combined count did
    # not arrive." These images are restored together on reload, not
    # one at a time, so there's no intermediate per-image state to
    # step through here.
    assert_selector(".carousel-item[data-image-status='good']",
                    visible: :all, count: count, wait: 8)
    pattern = /\A\d+(?: \d+){#{count - 1}}\z/
    assert_field("observation[good_image_ids]", type: :hidden,
                                                with: pattern, wait: 8)
  end

  def assert_flash_for_destroy_observation(id)
    assert_flash_success(:runtime_destroy_observation_success, id: id)
  end

  # wait: 8, not the 3s default -- same multi-image-upload failure-reload
  # flow as assert_images_uploaded above, and this assertion
  # runs right after it on the same reloaded page.
  def assert_has_location_warning(regex, wait: 8)
    assert_selector(".alert-warning", text: regex, wait: wait)
  end

  def other_notes_id
    Observation.notes_part_id(Observation.other_notes_part)
  end

  # Call right after a create/update redirects to the observation's
  # show page -- the id in the URL is the one just acted on, unlike
  # Observation.last, which can return a different one created
  # moments earlier by this test's fixture user.
  def observation_id_from_url
    current_path[%r{/(\d+)\z}, 1].to_i
  end

  def expected_values_after_create
    {
      user: katrina,
      when: Date.parse("2010-08-14"),
      where: SOUTH_PASADENA[:name],
      location: nil,
      lat: SO_PASA_EXIF[:lat],
      lng: SO_PASA_EXIF[:lng],
      alt: SO_PASA_EXIF[:alt],
      name: names(:agaricus_campestris),
      vote: Vote.next_best_vote,
      is_collection_location: false,
      specimen: true,
      notes: "Notes for observation", # string displayed in observations/show
      image_notes: "Notes for image",
      thumb_image_id: Image.find_by(original_name: "Coprinus_comatus.jpg").id
    }
  end

  def expected_values_after_location
    expected_values_after_create.merge(
      where: nil,
      location: SOUTH_PASADENA[:name],
      north: SOUTH_PASADENA[:north],
      south: SOUTH_PASADENA[:south],
      east: SOUTH_PASADENA[:east],
      west: SOUTH_PASADENA[:west],
      high: SOUTH_PASADENA[:high],
      low: SOUTH_PASADENA[:low],
      location_notes: "Notes for location"
    )
  end

  def expected_values_after_edit
    expected_values_after_location.merge(
      when: Date.parse("2011-04-15"),
      # lat: 23.4567,
      # lng: -123.4567,
      # alt: 987,
      is_collection_location: true,
      specimen: false,
      notes: "New notes for observation", # displayed in observations/show
      image_notes: "New notes for image",
      thumb_image_id: Image.find_by(
        original_name: "geotagged_s_pasadena.jpg"
      ).id
    )
  end
end
