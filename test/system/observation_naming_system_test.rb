# frozen_string_literal: true

require("application_system_test_case")

class ObservationNamingSystemTest < ApplicationSystemTestCase
  def test_add_and_edit_naming
    obs = observations(:coprinus_comatus_obs)

    rolf = users("rolf")
    login!(rolf)

    assert_link("Your Observations")
    click_on("Your Observations")
    # obs = observations(:peltigera_obs)

    assert_selector("body.observations__index")
    assert_link(text: /#{obs.text_name}/)
    click_link(text: /#{obs.text_name}/)

    assert_selector("body.observations__show")
    assert_selector("#observation_namings")

    # new naming
    n_d = names(:namings_deprecated) # Xa current
    nd1 = names(:namings_deprecated_1)

    scroll_to(find_by_id("observation_namings"), align: :center)
    within("#observation_namings") do
      assert_link(text: /Propose/)
      click_link(text: /Propose/)
    end

    assert_selector("#modal_obs_#{obs.id}_naming", wait: 3)
    assert_selector("#obs_#{obs.id}_naming_form", wait: 3)
    within("#obs_#{obs.id}_naming_form") do
      assert_field("naming_name", wait: 4)
      fill_in_autocompleter("naming_name", with: nd1.text_name)
      assert_no_selector(".auto_complete")
      click_commit
    end

    assert_selector(
      "#modal_obs_#{obs.id}_naming_flash",
      text: :form_observations_there_is_a_problem_with_name.t.html_to_ascii
    )
    assert_selector("#name_messages", text: /deprecated/)

    within("#obs_#{obs.id}_naming_form") do
      fill_in("naming_name", with: "")
      fill_in_autocompleter("naming_name", with: n_d.text_name)
      assert_no_selector(".auto_complete")
      assert_selector("#naming_vote_value")
      select("Doubtful", from: "naming_vote_value")
      click_commit
    end
    assert_no_selector("#modal_obs_#{obs.id}_naming", wait: 6)

    # Test problems have occurred here: Something in
    # Observations::NamingsController#create seems to execute before the
    # previous action can rewrite the cookie, so we lose the session_user.
    # When this happens, naming_table is refreshed with no edit/destroy buttons.
    scroll_to(find_by_id("observation_namings"), align: :center)
    within("#observation_namings") do
      assert_link(text: /#{n_d.text_name}/, wait: 10)
    end

    nam = Naming.find_by(name: n_d, observation: obs)
    assert_not_nil(nam, "Cannot find Naming")
    pre_vote_percent = find("#observation_naming_#{nam.id} .vote-percent").
                       text
    within("#observation_namings") do
      assert_selector(".destroy_naming_link_#{nam.id}")
      assert_selector("#naming_vote_form_#{nam.id}")
      select("Could Be", from: "vote_value_#{nam.id}")
    end

    assert_no_selector("#modal_progress_spinner")
    assert_selector("#title", text: /#{obs.text_name}/)
    # "Could Be" doesn't change the title, so the checks above pass
    # the same way whether or not this vote has landed server-side --
    # the next `select` fires a second request on the same naming/
    # user Vote row that can race it if it hasn't. The vote percent
    # cell is recalculated on every vote regardless of whether
    # consensus changes, so waiting for it to differ from its
    # pre-vote reading proves the round trip finished before the
    # next vote is cast -- asserting a specific percentage here
    # would be fragile to any change in the weighting fixtures use.
    within("#observation_naming_#{nam.id}") do
      assert_no_selector(".vote-percent", text: pre_vote_percent, wait: 10)
    end

    within("#observation_namings") do
      assert_link(text: /#{n_d.text_name}/)
      assert_selector("#naming_vote_form_#{nam.id}")
      select("I'd Call It That", from: "vote_value_#{nam.id}")
    end

    # The "Saving…" progress spinner appears + disappears too fast to
    # catch reliably under Cuprite (the previous `assert_selector(
    # "#modal_progress_spinner", wait: 4)` flaked). Skip the mid-save
    # check and assert the reliable post-conditions: spinner is gone
    # (Capybara's default wait absorbs any tail of the save) and the
    # title bar reflects the new consensus naming. Title text only
    # updates AFTER the vote round-trip completes, so it's a
    # strictly-stronger signal that the save landed.
    assert_no_selector("#modal_progress_spinner")
    assert_selector("#title", text: /#{nam.text_name}/)

    # check that there is a vote "index" tally with this naming
    within("#observation_namings") do
      assert_link(href: "/observations/#{obs.id}/namings/#{nam.id}/votes")
      click_link(href: "/observations/#{obs.id}/namings/#{nam.id}/votes")
    end
    assert_selector("#modal_naming_votes_#{nam.id}")

    within("#modal_naming_votes_#{nam.id}") do
      assert_text(nam.text_name)
      find(:css, ".close").click
    end
    assert_no_selector("#modal_naming_votes_#{nam.id}")

    # Test the link to the naming name and user
    within("#observation_namings") do
      assert_link(text: /#{n_d.text_name}/)
      click_link(text: /#{n_d.text_name}/)
    end
    assert_selector("body.names__show", wait: 15)
    page.go_back

    # Test the link to the naming user... whoa, this takes too long!
    # Re-add this test when the user page is sped up.
    # within("#observation_namings") do
    #   assert_link(text: /#{rolf.login}/)
    #   click(text: /#{rolf.login}/)
    # end
    # assert_selector("body.users__show", wait: 30)
    # page.go_back

    # Test the edit naming form link.
    within("#observation_namings") do
      assert_link(text: /#{n_d.text_name}/)
      assert_selector(".edit_naming_link_#{nam.id}")
      find(:css, ".edit_naming_link_#{nam.id}").trigger("click")
    end
    assert_selector("#modal_obs_#{obs.id}_naming_#{nam.id}", wait: 3)
    assert_selector("#obs_#{obs.id}_naming_#{nam.id}_form", wait: 3)
    # Verify vote field renders and the BS3 collapse toggle expands
    # the reasons textarea when its checkbox is toggled on.
    within("#obs_#{obs.id}_naming_#{nam.id}_form") do
      assert_selector("#naming_vote_value", wait: 4)
      # All reason textareas exist (some may already be expanded if
      # their reason is server-rendered as `used?`).
      assert_selector("[id^='naming_reasons_'][id$='_notes']", wait: 4)
      # Find a reason whose textarea is currently collapsed, toggle
      # its checkbox, and verify the textarea expands. Use reason 4
      # (no-default) — reason 1 is pre-checked server-side for new
      # namings (NAMING_RECOGNIZED_BY_SIGHT default).
      assert_selector("#naming_reasons_4_notes", visible: :all)
      find_by_id("naming_reasons_4_check").click
      assert_selector(
        "#naming_reasons_4_notes.#{Components::Collapsible::EXPANDED_CLASS}",
        wait: 4
      )
    end
    within("#modal_obs_#{obs.id}_naming_#{nam.id}") do
      find(:css, ".close").click
    end
    assert_no_selector("#modal_obs_#{obs.id}_naming_#{nam.id}")

    within("#observation_namings") do
      assert_link(text: /#{n_d.text_name}/)
      assert_selector(".destroy_naming_link_#{nam.id}")
    end
    click_and_confirm(find(:css, ".destroy_naming_link_#{nam.id}"))
    within("#observation_namings") do
      assert_no_link(text: /#{n_d.text_name}/, wait: 3)
    end
    assert_selector("#title", text: /#{obs.text_name}/)
  end
end
