# frozen_string_literal: true

require("application_system_test_case")

class ObservationShowSystemTest < ApplicationSystemTestCase
  setup do
    @obs = observations(:peltigera_obs)
  end

  def test_visit_show_observation
    # # browser = page.driver.browser
    rolf = users("rolf")
    login!(rolf)

    assert_link("Your Observations")
    click_on("Your Observations")

    # `body.observations__index` alone matches both the filtered target
    # page AND the unfiltered `/observations` page Turbo may still be
    # showing mid-navigation (login redirects to bare `observations_path`,
    # so that's genuinely on screen before this click's own page loads) --
    # a login-warmed vs. cold Puma/Chrome start made this race visible
    # only sometimes. Assert on the URL actually landing on `by_user=`
    # so Capybara's own retry waits for the real navigation to finish.
    assert_current_path(observations_path(by_user: rolf.id))
    assert_selector("body.observations__index")
    assert_link(text: /#{@obs.text_name}/)
    click_link(text: /#{@obs.text_name}/)
    assert_selector("body.observations__show")

    assert_selector(".print_label_observation_#{@obs.id}")
  end

  # `obs-show-layout` (app/javascript/controllers/
  # obs-show-layout_controller.js) moves the Details panel across the
  # 992px breakpoint: first in the right column on desktop, right
  # after the carousel on mobile. Every other panel keeps the same
  # relative order at both widths, so only Details needs a position
  # check here.
  def test_details_panel_relocates_across_breakpoint
    rolf = users("rolf")
    login!(rolf)
    visit(observation_path(@obs))
    assert_selector("body.observations__show")

    # Checks the position of the `details` target wrapper itself,
    # not `#observation_details` -- Details' own internal markup
    # (how many layers Panel nests its content in) isn't this test's
    # concern, only where the Stimulus controller puts the wrapper.
    details = "[data-obs-show-layout-target='details']"

    # Cuprite's default system-test window is 1200x800 (>= 992px).
    assert_selector("[data-obs-show-layout-target='rightColumn'] > " \
                     "#{details}:first-child")

    page.current_window.resize_to(500, 800)
    assert_selector("[data-obs-show-layout-target='carousel'] + #{details}")

    page.current_window.resize_to(1200, 800)
    assert_selector("[data-obs-show-layout-target='rightColumn'] > " \
                     "#{details}:first-child")
  end

  def test_add_and_edit_collection_numbers
    rolf = users("rolf")
    login!(rolf)
    visit(observation_path(@obs))
    assert_selector("body.observations__show")

    scroll_to(find_by_id("observation_collection_numbers"), align: :center)
    within("#observation_collection_numbers") do
      assert_link(:add_object.t(type: :collection_number))
      # Link is too small to click normally, use trigger
      find_link(:add_object.t(type: :collection_number)).trigger("click")
    end

    assert_selector("#modal_collection_number", wait: 6)

    # Generate unique collection number and name using timestamp
    timestamp = Time.now.to_i
    unique_number = "TEST-#{timestamp}"
    unique_name = "TestCollector-#{timestamp}"

    # Test validation - submit without required collector name
    within("#modal_collection_number") do
      assert_field("collection_number_name")
      assert_field("collection_number_number")
      fill_in("collection_number_name", with: "") # Explicitly clear
      fill_in("collection_number_number", with: unique_number)
      click_commit
    end
    # Modal should stay open with validation error
    assert_selector("#modal_collection_number", wait: 5)
    within("#modal_collection_number") do
      assert_text(/missing|required/i)
    end

    # Now fill in the missing name and resubmit
    within("#modal_collection_number") do
      fill_in("collection_number_name", with: unique_name)
      click_commit
    end
    # Modal should close after successful submission
    assert_no_selector("#modal_collection_number", wait: 5)

    c_n = CollectionNumber.find_by(name: unique_name, number: unique_number)
    assert_not_nil(c_n, "Cannot find CollectionNumber")

    within("#observation_collection_numbers") do
      assert_link(text: /#{unique_number}/)
      assert_link(:edit_collection_number.l)
      find_link(:edit_collection_number.l).trigger("click")
    end

    assert_selector("#modal_collection_number_#{c_n.id}", wait: 6)
    # Wait for the fade-in to finish so a click can't land on the backdrop.
    assert_selector(".modal-backdrop.#{EXPANDED}", wait: 2)

    # Edit to a new unique number
    updated_number = "#{unique_number}-UPDATED"
    within("#modal_collection_number_#{c_n.id}") do
      assert_field("collection_number_number")
      fill_in("collection_number_number", with: updated_number)
      click_commit
    end
    assert_no_selector("#modal_collection_number_#{c_n.id}")

    within("#observation_collection_numbers") do
      assert_link(text: /#{updated_number}/)
    end

    assert_equal(c_n.reload.number, updated_number)

    # try remove button (uses turbo_confirm modal)
    within("#observation_collection_numbers") do
      assert_button(:remove.ti)
      find(:css, ".remove_collection_number_link_#{c_n.id}").click
    end
    # confirm modal appears
    assert_selector("#mo_confirm", visible: :visible)
    within("#mo_confirm") do
      click_button(class: "btn-danger")
    end
    assert_no_selector("#mo_confirm", visible: :visible)
    assert_no_link(text: /#{updated_number}/)
  end

  def test_add_and_edit_herbarium_records
    rolf = users("rolf")
    login!(rolf)
    visit(observation_path(@obs))
    assert_selector("body.observations__show")

    # Has a fungarium record: :field_museum_record. Try edit
    fmr = herbarium_records(:field_museum_record)
    within("#observation_herbarium_records") do
      assert_link(text: /#{fmr.accession_number}/)
      assert_link(:edit_herbarium_record.l)
      find_link(:edit_herbarium_record.l).trigger("click")
    end

    assert_selector("#modal_herbarium_record_#{fmr.id}", wait: 6)
    # Wait for the fade-in to finish so a click can't land on the backdrop.
    assert_selector(".modal-backdrop.#{EXPANDED}", wait: 2)

    # Edit herbarium record
    within("#modal_herbarium_record_#{fmr.id}") do
      # Verify herbarium name field exists
      assert_field("herbarium_record_herbarium_name")

      # Verify has_id_indicator (green check) exists (may not be visible yet)
      # Uses namespaced target: data-autocompleter--herbarium-target
      assert_selector(
        "span.has-id-indicator" \
        "[data-autocompleter--herbarium-target='hasIdIndicator']",
        visible: :all
      )

      # Edit accession number
      assert_field("herbarium_record_accession_number")
      fill_in("herbarium_record_accession_number", with: "6234234")
      click_commit
    end
    # Modal should close after successful submission
    assert_no_selector("#modal_herbarium_record_#{fmr.id}", wait: 5)

    within("#observation_herbarium_records") do
      assert_link(text: /6234234/)
    end

    # Test remove herbarium record (uses turbo_confirm modal)
    within("#observation_herbarium_records") do
      # Verify remove button has text-danger class
      assert_selector("button.text-danger", text: :remove.ti)
      click_button(:remove.ti)
    end
    # confirm modal appears
    assert_selector("#mo_confirm", visible: :visible)
    within("#mo_confirm") do
      click_button(class: "btn-danger")
    end
    assert_no_selector("#mo_confirm", visible: :visible)

    # Record should be removed from the list
    within("#observation_herbarium_records") do
      assert_no_link(text: /6234234/)
    end
  end

  def test_add_and_edit_sequences
    rolf = users("rolf")
    login!(rolf)
    visit(observation_path(@obs))
    assert_selector("body.observations__show")

    # new sequence -- scope to the sequences section, since several
    # other sub-panels also show their own add-link on this page.
    within("#observation_sequences") do
      assert_link(:add_object.t(type: :sequence))
      find_link(:add_object.t(type: :sequence)).trigger("click")
    end

    assert_selector("#modal_sequence", wait: 6)

    # Test validation - submit with invalid DNA sequence
    within("#modal_sequence") do
      assert_field("sequence_locus")
      assert_field("sequence_bases")
      assert_select("sequence_archive")
      assert_field("sequence_accession")
      assert_field("sequence_notes")
      fill_in("sequence_locus", with: "LSU")
      fill_in("sequence_bases", with: "not a valid DNA sequence")
      select("UNITE", from: "sequence_archive")
      fill_in("sequence_accession", with: "323232")
      click_commit
    end
    # Modal should stay open with validation error
    assert_selector("#modal_sequence", wait: 5)
    within("#modal_sequence") do
      assert_text(/invalid code/i)
    end

    # Now fix with valid DNA sequence and resubmit
    bfs = sequences(:bare_formatted_sequence)
    within("#modal_sequence") do
      fill_in("sequence_bases", with: bfs.bases)
      click_commit
    end
    # Modal should close after successful submission
    assert_no_selector("#modal_sequence", wait: 5)

    # edit sequence
    seq = Sequence.find_by(accession: "323232", bases: bfs.bases)
    assert_not_nil(seq, "Cannot find Sequence")
    within("#observation_sequences") do
      assert_link(text: /LSU/)
      assert_link(:edit.ti)
      find(:css, ".edit_sequence_link_#{seq.id}").trigger("click")
    end

    within("#modal_sequence_#{seq.id}") do
      fill_in("sequence_notes", with: "Oh yea.")
      click_commit
    end
    assert_equal("Oh yea.", seq.reload.notes)
    assert_no_selector("#modal_sequence_#{seq.id}")

    # try remove button (uses turbo_confirm modal)
    within("#observation_sequences") do
      assert_button(:destroy_object.t(type: :sequence))
      find(:css, ".destroy_sequence_link_#{seq.id}").click
    end
    # confirm modal appears
    assert_selector("#mo_confirm", visible: :visible)
    within("#mo_confirm") do
      click_button(class: "btn-danger")
    end
    assert_no_selector("#mo_confirm", visible: :visible)

    # Wait for the flash triggered by the delete action
    # so the link check doesn't race a still-in-flight page
    # in a parallel test.
    assert_flash_success(
      :runtime_destroyed_id.t(type: :sequence, value: seq.id.to_s), wait: 5
    )
    assert_no_link(text: /LSU/)
  end

  # Add flow lives in the "Shared with" badge line now; edit/destroy of
  # an individual link are no longer reachable from the obs page (only
  # the read-only accordion info pane is) -- edit/update/destroy are
  # still covered at the controller-test level in
  # observations/external_links_controller_test.rb.
  def test_add_external_link_and_view_shared_with_badge
    login!(users("mary"))
    visit(observation_path(@obs))
    assert_selector("body.observations__show")

    site = external_sites(:mycoportal)
    within("#observation_external_links") do
      assert_link(text: :add_object.t(type: :external_link))
      find_link(:add_object.t(type: :external_link)).trigger("click")
    end

    assert_selector("#modal_external_link")
    within("#modal_external_link") do
      select(site.name, from: "external_link_external_site_id")
      fill_in("external_link_external_id", with: "12212326")
      click_commit
    end
    assert_no_selector("#modal_external_link", wait: 5)

    mcp_link = ExternalLink.find_by(external_id: "12212326",
                                    external_site: site)
    assert_not_nil(mcp_link, "Cannot find ExternalLink")

    # A second site's link, created directly (not via the UI) so the
    # accordion has two badges to switch between.
    inat = external_sites(:inaturalist)
    inat_link = ExternalLink.create!(
      user: users("mary"), target: @obs, external_site: inat,
      external_id: "99887766"
    )
    visit(observation_path(@obs))

    within("#observation_external_links") do
      assert_link(text: "MCP")
      # CSS `.text-uppercase` renders the "iNat" badge text as "INAT" --
      # match the visible rendering, not the source-code casing.
      assert_link(text: "INAT")
      find("a[data-target='#pane_#{inat_link.id}']").trigger("click")
    end

    # Clicking iNat opens its pane, Turbo-fetching the frame content.
    assert_selector("#pane_#{inat_link.id}.#{EXPANDED}", wait: 6)
    within("#pane_#{inat_link.id}") { assert_text(/iNaturalist/) }

    within("#observation_external_links") do
      find("a[data-target='#pane_#{mcp_link.id}']").trigger("click")
    end

    # Clicking MCP closes iNat's pane (accordion) and opens MCP's own.
    assert_selector("#pane_#{mcp_link.id}.#{EXPANDED}", wait: 6)
    within("#pane_#{mcp_link.id}") { assert_text(/MyCoPortal/) }
    assert_no_selector("#pane_#{inat_link.id}.#{EXPANDED}")
  end
end
