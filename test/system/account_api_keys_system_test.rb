# frozen_string_literal: true

require("application_system_test_case")

class AccountAPIKeysSystemTest < ApplicationSystemTestCase
  def test_api_keys
    mary = users("mary")
    # Mary has one existing api key, "marys_api_key"
    marys_api_key = api_keys("marys_api_key")
    login!(mary)
    visit(account_api_keys_path)

    assert_selector("body.api_keys__index")
    within("#account_api_keys_table") do
      assert_selector("#api_key_#{marys_api_key.id}")
      # needs `as_displayed` because single quote gets converted to "smart"
      # apostrophe and encoded by `t`. Otherwise Capybara will not find the
      # HTML entity `&#8217;` and the character `’` equivalent.
      assert_selector("#notes_#{marys_api_key.id} span.current_notes",
                      text: marys_api_key.notes.t.as_displayed)
    end
    # Add a new api key — the trigger is a real `<a>` link (so it
    # falls back to /account/api_keys/new without JS); with JS,
    # Bootstrap collapse.js intercepts the click to expand the
    # inline form.
    find_by_id("new_key_button").click
    assert_selector("#new_api_key_form")
    within("#new_api_key_form") do
      fill_in("api_key_notes", with: "New key idea")
      click_commit
    end

    # Should re-render the index
    assert_selector("body.api_keys__index")
    assert_flash_success(:account_api_keys_create_success)

    new_api_key = APIKey.find_by(notes: "New key idea")
    assert_not_nil(new_api_key, "Cannot find APIKey")
    within("#account_api_keys_table") do
      assert_selector("#api_key_#{new_api_key.id}")
      assert_selector("#notes_#{new_api_key.id} span.current_notes",
                      text: "New key idea")
    end
    within("#notes_#{new_api_key.id}") do
      find("[data-role='edit_api_key']").click
    end

    assert_selector("#edit_api_key_#{new_api_key.id}_form")
    within("#edit_api_key_#{new_api_key.id}_form") do
      # Change the notes
      fill_in("api_key_#{new_api_key.id}_notes", with: "Reconsidered key idea")
      click_commit
    end

    # Should re-render the index
    assert_selector("body.api_keys__index")
    assert_flash_success(:account_api_keys_updated)

    within("#account_api_keys_table") do
      assert_selector("#api_key_#{new_api_key.id}")
      assert_selector("#notes_#{new_api_key.id} span.current_notes",
                      text: "Reconsidered key idea")
    end
    # Remove the first api key
    click_and_confirm(find("#remove_api_key_#{marys_api_key.id}"))

    # Should re-render the index
    assert_selector("body.api_keys__index")
    assert_flash_success(:account_api_keys_removed_some, num: 1)

    within("#account_api_keys_table") do
      refute_selector("#api_key_#{marys_api_key.id}")
    end

    # Activate an unverified key
    unverified = APIKey.new({ user_id: mary.id, notes: "unverified" })
    unverified.save!
    # Reload the page after this artificial intervention
    visit(account_api_keys_path)
    within("#account_api_keys_table") do
      assert_selector("#api_key_#{unverified.id}")
      click_button("activate_api_key_#{unverified.id}")
    end

    assert_selector("body.api_keys__index", wait: 6)
    assert_flash_success(:account_api_keys_activated, notes: unverified.notes)
  end
end
