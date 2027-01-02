# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Images::FieldSlipExtracts
  class EditTest < ComponentTestCase
    # A proxy, not an include: including url_helpers makes MiniTest
    # pick up route helpers named test_* as test methods.
    def routes
      Rails.application.routes.url_helpers
    end

    def setup
      super
      @user = users(:rolf)
      @obs = observations(:minimal_unknown_obs)
      @image = images(:in_situ_image)
      @obs.images << @image unless @obs.images.include?(@image)
      @project = projects(:eol_project)
    end

    def extract_with(fields: {}, confidence: {}, template: "mo", **flags)
      FieldSlipExtract.record(
        image: @image, user: @user, prompt_version: "1",
        result: FieldSlip::Extractor::Result.new(
          provider: "gemini", model: "gemini-3.6-flash", raw: {},
          fields: fields, confidence: confidence, template: template, **flags
        )
      )
    end

    # `view:` holds the page's other props.
    def render_page(view: {}, **)
      render(Edit.new(extract: extract_with(**), observation: @obs,
                      user: @user, **view))
    end

    def test_renders_a_row_per_field_read
      html = render_page(fields: { "Collector" => "Scott Shapiro",
                                   "Substrate" => "wood" })

      assert_html(html, "input[name='value[Collector]'][value='Scott Shapiro']")
      assert_html(html, "input[name='value[Substrate]'][value='wood']")
      assert_html(html, "input[name='use[Collector]']")
    end

    def test_omits_fields_the_model_read_nothing_for
      html = render_page(fields: { "Collector" => "Scott Shapiro" })

      assert_no_html(html, "input[name='value[Substrate]']")
    end

    # A single-line input drops the newlines from its value, gluing a
    # slip's multi-line Notes together on save; a textarea keeps them.
    def test_multiline_values_render_a_textarea
      html = render_page(fields: {
                           "Notes" => "Phenolic odor\nYellow staining",
                           "Collector" => "Scott Shapiro"
                         })

      assert_html(html, "textarea[name='value[Notes]']", text: "Phenolic odor")
      assert_html(html, "textarea[name='value[Notes]']",
                  text: "Yellow staining")
      assert_html(html, "input[name='value[Collector]']",
                  count: 1)
      assert_no_html(html, "textarea[name='value[Collector]']")
    end

    # The name gets an autocompleter, which only renders its dropdown
    # and hidden id field when it has a real label -- `label: false`
    # silently drops the append slot they live in.
    def test_name_row_renders_a_live_autocompleter
      html = render_page(fields: { "ID" =>
                                   "Coprinus comatus" })

      assert_html(html, "[data-controller='autocompleter--name']")
      assert_html(html,
                  "[data-controller='autocompleter--name'] input[type=hidden]")
      assert_html(html, "label[for*='value_ID']")
    end

    def test_person_rows_suggest_participants
      html = render_page(fields: { "Collector" => "Scott Shapiro",
                                   "ID By" => "DHW" })

      ["Collector", "ID By"].each do |field|
        scope = "[data-controller='autocompleter--participant']"
        assert_html(html, "#{scope} input[name='value[#{field}]']")
        assert_html(html, "#{scope} [data-autocompleter--participant-target=" \
                          "'pulldown']")
      end
    end

    # Exactly one `_method`, and it says patch: a second `_method`
    # hidden (Superform's own `post`) made Turbo submit the review as
    # a bare POST -- routed to `create`, which re-queued the scan and
    # bounced straight back to this page instead of saving.
    def test_review_form_submits_as_patch
      html = render_page(fields: { "Collector" => "Scott Shapiro" })

      assert_html(html, "form[data-turbo='true']")
      assert_html(html, "input[name='_method'][value='patch']", count: 1)
    end

    # Ticked only when the ID already resolves to a name MO holds, so
    # creating a Name is always a deliberate act.
    def test_name_tick_defaults_on_for_a_known_name
      html = render_page(fields: { "ID" =>
                                   "Coprinus comatus" })

      assert_html(html, "input[name='use[ID]'][checked]")
    end

    def test_name_tick_defaults_off_for_an_unknown_name
      html = render_page(fields: { "ID" =>
                                   "Lumpy Bracket" })

      assert_html(html, "input[name='use[ID]']")
      assert_no_html(html, "input[name='use[ID]'][checked]")
      # The help is collapsed behind a (?) and opens above the text box.
      assert_html(html, "a[aria-controls='value_ID_help']")
      assert_html(html, "#value_ID_help.collapse + .input-group " \
                        "input[name='value[ID]']")
    end

    # Pins the SELECTED option, not just the menu's presence: a
    # type mismatch once left none selected (see `render_vote_field`).
    def test_name_section_defaults_the_vote_to_promising
      html = render_page(fields: { "ID" =>
                                   "Coprinus comatus" })

      assert_html(html, "select[name='vote']")
      assert_html(html,
                  "select[name='vote'] option[selected][value='2.0']")
      assert_html(html, "select[name='vote'] option[selected]", count: 1)
    end

    def test_no_name_section_when_nothing_was_read_for_it
      html = render_page(fields: { "Collector" => "Scott Shapiro" })

      assert_no_html(html, "#field_slip_extract_name")
    end

    # Marked, but still ticked -- see `Row#default_use?`.
    def test_conflicting_row_ticks_but_is_marked
      @obs.update!(collector: "Someone Else")

      html = render_page(fields: { "Collector" => "Scott Shapiro" })

      assert_html(html, "input[name='use[Collector]'][checked]")
      assert_html(html, ".field-slip-extract-conflict")
      assert_includes(html, "Someone Else")
    end

    # Saving a value the Observation already holds, even written another
    # way, changes nothing, so the row says so and offers no tick box.
    def test_agreeing_rows_say_so_and_offer_no_tick
      @obs.update!(collector: "Scott Shapiro")

      html = render_page(fields: { "Collector" => "S. Shapiro",
                                   "Location" => @obs.where })

      assert_no_html(html, "input[name='use[Collector]']")
      assert_no_html(html, "input[name='value[Collector]']")
      assert_no_html(html, "input[name='use[Location]']")
      assert_no_html(html, "#field_slip_extract_location")
      assert_no_html(html, ".field-slip-extract-conflict")
      matches = Nokogiri::HTML(html).css("td small").map(&:text)
      assert_equal(2, matches.count(:field_slip_extract_matches.l))
    end

    # Ticking it would add a second Naming or reset the reviewer's vote.
    def test_an_id_already_proposed_says_so_and_offers_no_tick
      name = names(:coprinus_comatus)
      Naming.create!(observation: @obs, name: name, user: @obs.user)

      html = render_page(fields: { "ID" => name.text_name })

      assert_html(html, "#field_slip_extract_name small",
                  text: :field_slip_extract_name_already_proposed.l(
                    name: name.text_name
                  ))
      assert_no_html(html, "input[name='use[ID]']")
      assert_no_html(html, "[name='value[ID]']")
      assert_no_html(html, "select[name='vote']")
    end

    def test_an_id_with_another_ending_names_the_naming_proposed
      name = names(:coprinus_comatus)
      Naming.create!(observation: @obs, name: name, user: @obs.user)

      html = render_page(fields: { "ID" => "Coprinus comata" })

      assert_html(html, "#field_slip_extract_name small",
                  text: :field_slip_extract_name_already_proposed.l(
                    name: name.text_name
                  ))
      assert_no_html(html, "input[name='use[ID]'][checked]")
    end

    def test_empty_current_value_ticks_by_default
      @obs.update!(collector: nil)

      html = render_page(fields: { "Collector" => "Scott Shapiro" })

      assert_html(html, "input[name='use[Collector]'][checked]")
    end

    # A field with no observation target and no attach action (dbg's
    # "State" box) gets the plain check-only cell, not a save checkbox.
    def test_a_targetless_field_renders_check_only
      html = render_page(template: "dbg",
                         fields: { "State" => "Colorado" })

      assert_no_html(html, "input[name='use[State]']")
      assert_html(html, "td small",
                  text: :field_slip_extract_check_only.l)
    end

    # ---------- flags ----------

    def test_flags_a_code_that_disagrees_with_the_attached_slip
      html = render_page(fields: { "Field Slip Code" => "NEMF-99999" })

      assert_includes(html, "NEMF-99999")
      assert_includes(html, @obs.field_slip.code)
      # The row itself states the check's outcome, not the generic
      # "cross-check only" that read as "nothing was read".
      assert_html(html, "td small",
                  text: :field_slip_extract_code_differs.l)
    end

    def test_no_code_flag_when_they_agree
      html = render_page(fields: { "Field Slip Code" => @obs.field_slip.code })

      assert_no_html(html, ".alert-danger")
      assert_html(html, "td small",
                  text: :field_slip_extract_code_matches.l)
    end

    # Naming the undefined abbreviation is what lets an admin add it,
    # which then improves every later slip.
    def test_flags_an_undefined_location_abbreviation
      @project.observations << @obs unless @project.observations.include?(@obs)

      html = render_page(fields: { "Location" => "EB2" })

      assert_includes(html, "EB2")
      assert_html(html, "a[href*='aliases/new']")
    end

    # The reported bug's other half: the Add-abbreviation link went to
    # whichever other project the observation was in, not the slip's.
    def test_alias_link_targets_the_slips_project
      @project.observations << @obs unless @project.observations.include?(@obs)
      slip_project = projects(:open_membership_project)
      @obs.field_slip.update_columns(project_id: slip_project.id)

      html = render_page(fields: { "Location" => "EB2" })

      assert_html(
        html,
        "a[href='#{routes.new_project_alias_path(
          project_id: slip_project.id
        )}']"
      )
    end

    def test_no_alias_flag_for_a_known_abbreviation
      @project.observations << @obs unless @project.observations.include?(@obs)
      ProjectAlias.create!(project: @project, name: "EB2",
                           target: locations(:albion))

      html = render_page(fields: { "Location" => "EB2" })

      assert_no_html(html, "a[href*='aliases/new']")
    end

    # Which setup produced these values is the part that stays useful
    # once extraction has moved on.
    def test_shows_its_provenance
      html = render_page(fields: { "Collector" => "A" })

      assert_includes(html, "gemini")
      assert_includes(html, "gemini-3.6-flash")
    end

    def test_low_confidence_is_called_out
      html = render_page(fields: { "Date" => "2026-07-30" },
                         confidence: { "Date" => "low" })

      assert_includes(html, "low")
    end

    # ---------- other codes ----------

    # A purely numeric Other Codes is an iNat observation id in
    # practice, so the flag ticks itself.
    def test_numeric_other_codes_ticks_the_inat_flag
      html = render_page(fields: { "Other Codes" => "386717373" })

      assert_html(html, "input[name='inat'][checked]")
    end

    # Free text goes in that box too, so the flag stays clear for
    # anything that isn't a bare number.
    def test_non_numeric_other_codes_leaves_the_flag_clear
      html = render_page(fields: { "Other Codes" => "Herbarium 42-A" })

      assert_html(html, "input[name='inat']")
      assert_no_html(html, "input[name='inat'][checked]")
    end

    def test_an_unbroken_misplaced_inat_number_says_it_is_ticked
      html = render_page(fields: { "Notes" => "Photo 386693046" })

      assert_html(html, "input[name='use[Other Codes]'][checked]")
      assert_html(html, "small",
                  text: :field_slip_extract_inat_suggested_ticked.l(
                    field: "Notes"
                  ))
    end

    def test_the_observations_inat_link_opens_a_new_tab
      @obs.update_columns(
        notes: { Other_Codes: FieldSlipNotesBuilder.inat_link("386905304") }
      )
      html = render_page(fields: { "Other Codes" => "386905304" })

      url = "#{FieldSlipNotesBuilder::INAT_OBSERVATION_URL}386905304"
      assert_html(html, "a[href=\"#{url}\"][target=\"_blank\"]",
                  text: "iNat 386905304")
    end

    def test_the_slip_photo_opens_its_image_page_in_a_new_tab
      html = render_page(fields: { "Collector" => "Scott Shapiro" })

      path = routes.image_path(@image.id)
      assert_html(html, "a[href=\"#{path}\"][target=\"_blank\"]")
    end

    def test_no_inat_flag_without_other_codes
      html = render_page(fields: { "Collector" => "Scott Shapiro" })

      assert_no_html(html, "input[name='inat']")
    end

    # The slip read put the iNat number in Notes, broken up: it is
    # offered in Other Codes, flagged as an iNat id, but not ticked.
    def test_offers_a_misplaced_inat_number_unticked
      html = render_page(fields: { "Notes" => "Photo 3873/4240" })

      assert_html(html, "input[name='value[Other Codes]'][value='3873/4240']")
      assert_html(html, "input[name='inat'][checked]")
      assert_html(html, "input[name='use[Other Codes]']")
      assert_no_html(html, "input[name='use[Other Codes]'][checked]")
      assert_html(html, "small",
                  text: :field_slip_extract_inat_suggested.l(field: "Notes"))
    end

    # ---------- links ----------

    def test_links_the_observation_and_its_occurrence_siblings
      other = observations(:coprinus_comatus_obs)
      slip = FieldSlip.find_or_create_by_code("OPEN-0990", @user)
      [@obs, other].each do |obs|
        obs.update_column(:occurrence_id, nil)
        obs.update!(field_slip: slip)
      end

      html = render_page(fields: { "Collector" => "Scott Shapiro" })

      own = routes.permanent_observation_path(@obs.id)
      sibling = routes.permanent_observation_path(other.id)
      assert_html(html, "a[href='#{own}']",
                  text: :field_slip_extract_observation_link.l)
      assert_html(html, "a[href='#{sibling}']", text: other.id.to_s)
    end

    def test_no_sibling_links_outside_an_occurrence
      @obs.update_column(:occurrence_id, nil)
      html = render_page(fields: { "Collector" => "Scott Shapiro" })

      assert_html(html,
                  "a[href='#{routes.permanent_observation_path(@obs.id)}']")
      links = Nokogiri::HTML(html).css("p").find do |para|
        para.text.include?(:field_slip_extract_observation_link.l)
      end
      assert_not_includes(links.text, :field_slip_extract_same_occurrence.l)
    end

    # ---------- template ----------

    # A slip on another event's layout was seen but not read; the page
    # says so instead of showing an empty table with no explanation.
    def test_flags_a_template_mismatch
      html = render_page(slip_present: true, template_matched: false)

      assert_html(html, ".alert-danger",
                  text: :field_slip_extract_template_mismatch.l[0, 40])
    end

    def test_no_mismatch_flag_for_a_matching_read
      html = render_page(fields: { "Collector" => "A" },
                         template_matched: true)

      assert_no_html(html, ".alert-danger")
    end

    # A dbg extract reviews through its own labels: Species gets the
    # name section, Location/Foray the locality section, iNaturalist
    # the flag.
    def test_dbg_extract_renders_its_own_fields
      html = render_page(template: "dbg",
                         fields: { "Species" => "Coprinus comatus",
                                   "Location/Foray" => "Crags Creek",
                                   "iNaturalist" => "10:29 388879492",
                                   "Plants" => "Spruce" })

      assert_html(html, "#field_slip_extract_name")
      assert_html(html, "input[name='use[Species]'][checked]")
      assert_html(html, "input[name='value[Location/Foray]']")
      assert_html(html, "input[name='value[Plants]'][value='Spruce']")
      assert_html(html, "input[name='inat'][checked]")
    end

    # ---------- locality ----------

    # Corrected through an autocompleter, like the ID: a table cell has
    # no room for the label one needs in order to work at all.
    def test_locality_renders_a_live_autocompleter
      html = render_page(fields: { "Location" => "Fulton, Co" })

      assert_html(html, "[data-controller='autocompleter--location']")
      assert_html(html, "#field_slip_extract_location")
    end

    # Unlike the ID, locality is an ordinary attribute write, so it
    # keeps its tick box.
    def test_locality_keeps_its_tick_box
      html = render_page(fields: { "Location" => "Fulton, Co" })

      assert_html(html, "input[name='use[Location]']")
    end

    # Typing a full MO location name back in is the slowest part of a
    # review, so an abbreviation the project already resolves is filled
    # in ready to accept -- with what the slip read shown above it.
    def test_locality_prefills_a_suggestion_from_the_projects_locations
      target = project_using(locations(:albion))

      html = render_page(fields: { "Location" => target.name[0, 6] })

      assert_html(html,
                  "input[name='value[Location]'][value='#{target.name}']")
      # The guess message renders its .t markup (the em dash) rather
      # than a double-escaped "&#8212;" entity.
      assert_html(html, ".alert-warning", text: "below — check")
    end

    def test_locality_keeps_what_was_written_when_nothing_matches
      html = render_page(fields: { "Location" => "Behind the barn" })

      assert_html(html,
                  "input[name='value[Location]'][value='Behind the barn']")
    end

    # The ambiguous-name radio choice has to submit with the Save
    # button so the resolver can pick the chosen Name. When the radios
    # sat outside the form, the choice was dropped and the round-trip
    # looped on the ambiguous name.
    def test_ambiguous_name_feedback_radios_render_inside_the_form
      options = [names(:coprinus_comatus), names(:agaricus_campestris)]
      html = render_page(fields: { "ID" => "Mycena" },
                         view: { given_name: "Mycena",
                                 name_feedback: { names: options } })

      assert_html(html,
                  "form input[type='radio'][name='chosen_name[name_id]']")
    end

    # ---------- proposed Names ----------

    def name_panels(html)
      Nokogiri::HTML(html).css("[id^='field_slip_extract_names_']")
    end

    def propose(obs, name, vote_cache)
      Naming.create!(observation: obs, name: name, user: @user,
                     vote_cache: vote_cache)
    end

    def test_names_panel_lists_the_consensus_first_in_a_new_tab
      @obs.update_column(:occurrence_id, nil)
      @obs.namings.destroy_all
      propose(@obs, names(:agaricus_campestris), 3)
      consensus = names(:coprinus_comatus)
      propose(@obs, consensus, 1)
      @obs.update_column(:name_id, consensus.id)

      panel = name_panels(render_page(fields: { "Collector" => "X" })).first
      links = panel.css("a[href^='/names/']")

      assert_includes(panel.text, :observation.ti)
      assert_equal(routes.name_path(consensus.id), links.first["href"])
      assert_equal(2, links.size)
      assert(links.all? { |link| link["target"] == "_blank" })
    end

    # The Observations in an Occurrence can disagree on the consensus;
    # the primary's comes first, though it isn't the lowest id and its
    # Naming has the lower score.
    def test_an_occurrences_primary_supplies_the_first_name
      occurrence = @obs.occurrence
      other = observations(:coprinus_comatus_obs)
      other.update_column(:occurrence_id, occurrence.id)
      first, primary = [@obs, other].sort_by(&:id)
      occurrence.update_column(:primary_observation_id, primary.id)
      [first, primary].each { |obs| obs.namings.destroy_all }
      primary_name = names(:coprinus_comatus)
      other_name = names(:agaricus_campestris)
      propose(primary, primary_name, 1)
      propose(first, other_name, 3)
      primary.update_column(:name_id, primary_name.id)
      first.update_column(:name_id, other_name.id)

      panel = name_panels(render_page(fields: { "Collector" => "X" })).
              find { |node| node["id"].end_with?("_#{primary.id}") }

      assert_not_nil(panel, "No panel for the Occurrence's primary")
      assert_equal(routes.name_path(primary_name.id),
                   panel.at_css("a[href^='/names/']")["href"])
    end

    def test_an_observation_without_namings_says_so
      @obs.update_column(:occurrence_id, nil)
      @obs.namings.destroy_all

      panel = name_panels(render_page(fields: { "Collector" => "X" })).first

      assert_includes(panel.text, :field_slip_extract_no_proposed_names.l)
    end

    def test_one_panel_per_occurrence_and_per_lone_observation
      other = observations(:coprinus_comatus_obs)
      other.update_column(:occurrence_id, nil)
      ObservationImage.where(image: @image).where.not(observation: @obs).
        delete_all
      other.images << @image
      occurrence = @obs.occurrence

      panels = name_panels(render_page(fields: { "Collector" => "X" }))

      assert_equal(2, panels.size)
      ids = panels.pluck("id")
      assert_includes(ids,
                      "field_slip_extract_names_#{other.id}")
      assert_includes(
        ids, "field_slip_extract_names_#{occurrence.primary_observation_id}"
      )
      occurrence_panel = panels.find do |panel|
        panel["id"].end_with?(occurrence.primary_observation_id.to_s)
      end
      occurrence.observations.each do |obs|
        assert_includes(occurrence_panel.at_css(".panel-heading").text,
                        obs.id.to_s)
      end
    end

    # ---------- links ----------

    def test_observation_links_open_in_a_new_tab
      html = render_page(fields: { "Collector" => "Scott Shapiro" })

      assert_html(html, "a[href='#{routes.permanent_observation_path(
        @obs.id
      )}'][target='_blank']",
                  text: :field_slip_extract_observation_link.l)
    end

    def test_aliases_link_uses_the_review_queues_project
      queue = projects(:open_membership_project)
      context = FieldSlip::ReviewContext.new(user: @user, observation: @obs,
                                             project: queue)
      html = render_page(fields: { "Collector" => "X" },
                         view: { context: context })

      assert_html(html, "a[href='#{routes.project_aliases_path(
        project_id: queue.id
      )}'][target='_blank']", text: :project_aliases.ti)
    end

    def test_aliases_link_falls_back_to_the_slips_project
      slip_project = @obs.field_slip.project

      html = render_page(fields: { "Collector" => "X" })

      assert_html(html, "a[href='#{routes.project_aliases_path(
        project_id: slip_project.id
      )}']")
    end

    def test_current_locality_links_to_its_location
      html = render_page(fields: { "Location" => "Fulton, Co" })

      assert_html(html, "#field_slip_extract_location a[href='#{
        routes.location_path(@obs.location_id)
      }'][target='_blank']", text: @obs.where)
    end

    def test_current_place_without_a_location_is_plain_text
      @obs.update_columns(location_id: nil, where: "Somewhere, Ohio, USA")

      html = render_page(fields: { "Location" => "Fulton, Co" })
      section = Nokogiri::HTML(html).at_css("#field_slip_extract_location")

      assert_includes(section.text, "Somewhere, Ohio, USA")
      assert_empty(section.css("a[href^='/locations/']"))
    end

    def test_the_form_comes_before_the_photo
      html = render_page(fields: { "Collector" => "X" })

      assert_operator(html.index("<form"), :<,
                      html.index("field_slip_extract_names_"))
    end

    private

    # Puts a second observation in the project at a known location, so
    # the suggestion has something to match against.
    def project_using(location)
      @project.observations << @obs unless @project.observations.include?(@obs)
      other = observations(:detailed_unknown_obs)
      unless @project.observations.include?(other)
        @project.observations << other
      end
      other.update!(location: location)
      location
    end
  end
end
