# frozen_string_literal: true

require("application_system_test_case")

class HelpIdentifySystemTest < ApplicationSystemTestCase
  def test_identify_index_naming_and_vote_ui
    browser = page.driver.browser
    rolf = users("rolf")
    login!(rolf)

    within("#navigation") do
      assert_link("Help Identify")
      click_on("Help Identify")
    end
    assert_selector("body.identify__index")

    obs = observations(:wolf_fart)
    assert_link(obs.text_name)
    assert_selector("#box_#{obs.id}")

    within("#box_#{obs.id}") do
      assert_selector(".theater-btn", visible: :all)
      first(".theater-btn", visible: :all).trigger("click").trigger("click")
    end
    # lightgallery specific:
    assert_selector(".lg-sub-html")
    within(".lg-sub-html") do
      click_on("Propose a Name")
    end
    assert_selector("#modal_obs_#{obs.id}_naming", wait: 12)
    assert_selector("#obs_#{obs.id}_naming_form")

    ncc = names(:coprinus_comatus)

    within("#obs_#{obs.id}_naming_form") do
      fill_in_autocompleter("naming_name", with: ncc.text_name,
                                           select_match: false)
      browser.keyboard.type(:tab)
      naming_name_field = find_field("naming_name")
      wrap = naming_name_field.ancestor(".dropdown")
      wrap.assert_matches_selector(".closed", wait: 3)
      select("Promising", from: "naming_vote_value")
      click_commit
    end
    assert_no_selector("#modal_obs_#{obs.id}_naming", wait: 3)
    assert_no_selector("#observation_identify_#{obs.id}")

    # lightgallery specific:
    assert_selector(".lg-container")
    within(".lg-container") do
      first(".lg-close").trigger("click")
    end
    assert_no_selector(".lg-container")

    assert_selector("#box_title_#{obs.id}", text: /#{ncc.text_name}/)
  end

  def test_mark_as_reviewed_ui
    rolf = users("rolf")
    login!(rolf)

    within("#navigation") do
      assert_link(class: "help_identify_link")
      click_link(class: "help_identify_link")
    end
    assert_selector("body.identify__index")

    box_ids = find_all(".grid-box").first(4).pluck(:id)
    first_three = box_ids.first(3)
    last_one = box_ids.fourth

    first_three.each do |box_id|
      assert_selector("##{box_id}")
      within("##{box_id}") do
        first(".caption-reviewed-link").trigger("click")
      end
    end
    page.driver.browser.refresh

    assert_selector("##{last_one}")
    first_three.each do |box_id|
      assert_no_selector("##{box_id}")
    end
  end

  # Test that marking an observation as reviewed in the lightbox syncs to the
  # grid box, and vice versa. This tests the Turbo Stream action and the
  # lightgallery controller's caption update functionality.
  def test_mark_as_reviewed_syncs_between_lightbox_and_grid_box
    rolf = users("rolf")
    login!(rolf)

    within("#navigation") do
      click_link(class: "help_identify_link")
    end
    assert_selector("body.identify__index")

    # Find an observation box that has an image (theater button)
    box_with_image = first(".grid-box:has(.theater-btn)")
    obs_id = box_with_image[:id].sub("box_", "")

    # Verify both checkboxes start unchecked
    within(box_with_image) do
      assert_no_checked_field("box_reviewed_#{obs_id}_lb")
    end

    # Open the lightbox
    within(box_with_image) do
      first(".theater-btn", visible: :all).trigger("click").trigger("click")
    end
    assert_selector(".lg-sub-html")

    # Verify the lightbox caption checkbox is also unchecked
    within(".lg-sub-html") do
      assert_no_checked_field("caption_reviewed_#{obs_id}")
    end

    # Mark as reviewed in the lightbox
    arm_submit_end_listener
    within(".lg-sub-html") do
      find(".caption-reviewed-link").click
    end
    wait_for_submit_end

    # Verify the grid box checkbox is now checked (synced via Turbo Stream)
    within(box_with_image) do
      assert_checked_field("box_reviewed_#{obs_id}_lb", wait: 5)
    end

    # Unmark in the lightbox, verify it syncs to grid box
    arm_submit_end_listener
    within(".lg-sub-html") do
      find(".caption-reviewed-link").click
    end
    wait_for_submit_end

    within(box_with_image) do
      assert_no_checked_field("box_reviewed_#{obs_id}_lb", wait: 5)
    end

    # Close the lightbox
    within(".lg-container") do
      first(".lg-close").trigger("click")
    end
    assert_no_selector(".lg-container")

    # Mark in the grid box by clicking the stretched-link wrapper --
    # a click here lands on its overlay, not the label underneath.
    arm_submit_end_listener
    find("#box_reviewed_toggle_#{obs_id}").trigger("click")
    wait_for_submit_end

    within(box_with_image) do
      assert_checked_field("box_reviewed_#{obs_id}_lb", wait: 5)
    end

    # Open the lightbox and verify the caption checkbox synced
    within(box_with_image) do
      first(".theater-btn", visible: :all).trigger("click").trigger("click")
    end
    assert_selector(".lg-sub-html")

    within(".lg-sub-html") do
      assert_checked_field("caption_reviewed_#{obs_id}", wait: 5)
    end

    # Unmark in the grid box, verify lightbox syncs
    within(box_with_image) do
      find(".caption-reviewed-link").trigger("click")
    end

    within(".lg-sub-html") do
      assert_no_checked_field("caption_reviewed_#{obs_id}", wait: 5)
    end

    # Clean up - close lightbox
    within(".lg-container") do
      first(".lg-close").trigger("click")
    end
  end

  private

  # Register before a click that triggers a Turbo submission --
  # `wait_for_submit_end` then polls for it. checked= flips
  # synchronously on click, well before the Turbo PUT it triggers
  # even starts, so neither checked state nor network-idle timing
  # proves the submission landed.
  def arm_submit_end_listener
    execute_script(<<~JS)
      window.__turboSubmitEnded = false;
      document.addEventListener("turbo:submit-end", () => {
        window.__turboSubmitEnded = true;
      }, { once: true });
    JS
  end

  def wait_for_submit_end(wait: 5)
    Timeout.timeout(wait) do
      loop do
        break if evaluate_script("window.__turboSubmitEnded")

        # rubocop:disable-next MO/NoSleepInSystemTests -- retry-loop
        # pacing; the line above is the state check on each pass.
        sleep(0.1)
      end
    end
  end
end
