# frozen_string_literal: true

require("test_helper")

# Controller tests for checklists
class ChecklistsControllerTest < FunctionalTestCase
  # Prove that Life List goes to correct page which has correct content
  def test_checklist_for_user
    login
    user = users(:rolf)
    expect = Name.joins(:observations).
             where({ observations: { user_id: user.id } }).distinct

    get(:index, params: { user_id: user.id })
    assert_match(/Checklist for #{user.name}/, css_select("title").text,
                 "Wrong page")
    prove_checklist_content(expect)
  end

  def test_checklist_marks_deprecated
    login
    # Order by id so the picked observation is the same under every test
    # seed / parallel-worker assignment. Previously an unordered `find_by`
    # returned different rows depending on MySQL's implementation-defined
    # ordering, which silently varied which user's checklist was
    # rendered and which branches of
    # `Views::Controllers::Checklists::Contents` got covered.
    # Excludes misspellings (`correct_spelling_id`) -- Checklist redirects
    # those into their correct spelling's row, which carries that row's
    # non-deprecated status, not the misspelling's.
    observation = Observation.joins(:name).
                  where(name: { deprecated: true, correct_spelling_id: nil }).
                  order(:id).first
    user = observation.user
    get(:index, params: { user_id: user.id })
    assert_select(".checklist li .mo-icon-approve")
  end

  # macrolepiota_rachodes/macrolepiota_rhacodes share a synonym_id -- a
  # project checklist with both observed marks each row and shows the
  # duplicate-synonyms footnote. (peltigera/petigera, used here until
  # the misspellings-redirect feature landed, no longer work for this:
  # petigera is a misspelling of peltigera and gets redirected into
  # peltigera's row instead -- see test_checklist_for_site in
  # checklist_test.rb for that coverage.)
  def test_checklist_marks_duplicate_synonyms
    login
    project = projects(:bolete_project)
    project.observations << Observation.create!(
      name: names(:macrolepiota_rachodes), user: users(:rolf),
      when: Time.zone.now
    )
    project.observations << Observation.create!(
      name: names(:macrolepiota_rhacodes), user: users(:rolf),
      when: Time.zone.now
    )

    get(:index, params: { project_id: project.id })

    assert_select(".checklist li .mo-icon-observations")
    assert_select("#checklist_contents p",
                  text: :checklist_duplicate_synonyms.l)
  end

  # Prove that Species List checklist goes to correct page with correct content
  def test_checklist_for_species_list
    login("mary")
    list = species_lists(:one_genus_three_species_list)
    expect = Name.joins(observations: :species_list_observations).
             where({ species_list_observations: { species_list_id: list.id } }).
             distinct

    get(:index, params: { species_list_id: list.id })
    assert_match(/Checklist for #{list.title}/, css_select("title").text,
                 "Wrong page")
    assert_select("#checklist_missing_panel", { count: 0 },
                  "No Missing Taxa panel without project context")

    prove_checklist_content(expect)
  end

  # A `project` param on a species-list checklist shows the project
  # banner, but the checklist itself stays list-scoped: taxon links go
  # to list observations and project admin tools stay hidden.
  def test_checklist_for_species_list_with_project_context
    login("dick") # an admin of bolete_project
    list = species_lists(:one_genus_three_species_list)
    project = projects(:bolete_project)

    get(:index, params: { species_list_id: list.id, project: project.id })

    assert_select_text_includes("#project_banner", project.title)
    assert_select(
      "li.nav-item a.nav-link.active[href=?]",
      species_lists_path(project: project.id),
      { count: 1 },
      "Observation Lists should be the active banner tab"
    )
    assert_match(/Checklist for #{list.title}/, css_select("title").text,
                 "Title should still be the species list's")
    assert_select(".checklist a[href*='list%3A#{list.id}']")
    assert_select("#checklist_species_panel a[href*='project%3A']",
                  count: 0)
    assert_select("#checklist_higher_panel a[href*='project%3A']",
                  count: 0)
    # Missing Taxa panel: project taxa absent from the list, with
    # counts and links matching the project checklist.
    assert_select("h4", text: :checklist_missing_taxa.l)
    fungi = names(:fungi)
    assert_select(
      "#checklist_missing_panel a[href*='project%3A#{project.id}']" \
      "[href*='name%3A#{fungi.id}']",
      { text: "Fungi" },
      "Missing taxon should link to the project-scoped observation list"
    )
    assert_select("#checklist_missing_panel li .count-badge",
                  { text: "1" }, "Missing taxon should show the project count")
    assert_select("#checklist_missing_panel a[href*='list%3A']", count: 0)
    assert_select(
      "form[action='#{project_target_names_path(project_id: project.id)}']",
      { count: 0 },
      "Project target-names admin widget belongs to the project " \
      "checklist, not a list checklist with project context"
    )
  end

  # Prove that Project checklist goes to correct page with correct content
  def test_checklist_for_project
    login
    project = projects(:one_genus_two_species_project)
    expect = Name.joins(observations: :project_observations).
             where({ observations: { project_observations:
                      { project_id: project.id } } }).distinct

    get(:index, params: { project_id: project.id })
    assert_select(".checklist .count-badge", text: "1")
    tab_title = :checklist_for_project_title.l(project: project.title)
    assert_includes(css_select("title").text, tab_title)
    assert_select("h1#title", text: /#{:checklist_for.l}/, count: 0)

    prove_checklist_content(expect)
  end

  def test_checklist_for_project_location
    login
    project = projects(:one_genus_two_species_project)
    location = locations(:burbank)
    expect = Name.joins(observations: :project_observations).
             where({ observations:
                         { project_observations: { project_id: project.id },
                           location: location } }).distinct

    get(:index, params: { project_id: project.id, location_id: location.id })
    assert_select(".checklist .count-badge", text: "1")
    assert_select(".checklist a[href*='location%3A#{location.id}']")
    assert_select("h4", text: /#{:checklist_for.t}/)
    assert_select("li.nav-item") do
      assert_select(
        "a.nav-link.active[href='/projects/#{project.id}/locations']",
        text: /Locations/
      )
    end
    prove_checklist_content(expect)
  end

  # Issue #4128 — Target/summary copy and three-panel layout for a project
  # with target names and a mix of observed / unobserved targets.
  def test_checklist_for_project_renders_target_summary_and_panels
    project = projects(:rare_fungi_project)
    # Observe one target (species-level). The other target stays unobserved.
    obs = Observation.create!(
      name: names(:coprinus_comatus),
      user: users(:rolf),
      when: Time.zone.now
    )
    project.observations << obs

    login
    get(:index, params: { project_id: project.id })

    assert_response(:success)
    # Line 1 — target-name summary.
    assert_select(
      "#checklist_contents div",
      text: /Target names: 2 total.*1 observed.*1 not yet observed/
    )
    # Line 2 — observed summary with synonyms-counted-once note.
    assert_select("#checklist_contents div",
                  text: /1 species observed \(synonyms counted once\)/)
    assert_select("#checklist_contents", text: /higher-level/, count: 0)
    # The two panels expected for this setup (one observed species
    # target + one unobserved target) render with their distinctive
    # headers. No higher-level taxa in this fixture, so that panel is
    # legitimately absent.
    assert_select("h4", text: /Unobserved target names/)
    assert_select("h4", text: /Species and below/)
    assert_select("#checklist_unobserved_panel")
    assert_select("#checklist_species_panel")
    assert_select("#checklist_higher_panel", count: 0)
    # Legend entry for the red X remove button (admin-only).
    assert_select("#checklist_contents p",
                  text: :checklist_target_remove_footnote.l)
    # Unobserved-target name link goes to the name page (a project-scoped
    # observation search would always be empty). Observed-target name
    # link still goes to the observations search.
    unobserved_id = names(:agaricus_campestris).id
    observed_id = names(:coprinus_comatus).id
    assert_select(
      "#checklist_unobserved_panel a[href='/names/#{unobserved_id}']"
    )
    assert_select(
      "#checklist_species_panel " \
      "a[href^='/observations?pattern='][href*='name%3A#{observed_id}']"
    )
  end

  def test_checklist_footnote_hidden_from_non_admin
    project = projects(:rare_fungi_project)
    login("mary") # mary is not an admin of rare_fungi_project
    get(:index, params: { project_id: project.id })

    assert_response(:success)
    assert_select("#checklist_contents p",
                  text: :checklist_target_remove_footnote.l, count: 0)
  end

  # With none of user_id/project_id/species_list_id, #index redirects
  # to the Names index filtered to names with observations.
  def test_checklist_for_site_redirects_to_names_index
    login

    get(:index)

    assert_redirected_to(names_path(has_observations: true))
  end

  def test_checklist_for_site_with_project_param_redirects_to_names_index
    login
    project = projects(:one_genus_two_species_project)

    get(:index, params: { project: project.id })

    assert_redirected_to(names_path(has_observations: true))
  end

  def test_checklist_for_project_logged_out
    project = projects(:one_genus_two_species_project)
    expect = Name.joins(observations: :project_observations).
             where({ observations: { project_observations:
                      { project_id: project.id } } }).distinct

    get(:index, params: { project_id: project.id })

    assert_response(:success)
    assert_equal("noindex", response.headers["X-Robots-Tag"])
    assert_select(".checklist li", count: expect.size)
    assert_select(".checklist .count-badge", text: "1")
    assert_select(".checklist a", count: 0)
    assert_select("#title a", count: 0)
    assert_select("#project_tabs", count: 0)
    assert_select("#project_login_prompt",
                  text: :project_banner_login_prompt.l)
    assert_select("#context_nav a", count: 0)
  end

  def test_checklist_for_species_list_logged_out
    list = species_lists(:one_genus_three_species_list)
    project = projects(:bolete_project)

    get(:index, params: { species_list_id: list.id, project: project.id })

    assert_response(:success)
    assert_select("#project_login_prompt")
    assert_select(".checklist .count-badge")
    assert_select("#checklist_missing_panel li i", text: "Fungi")
    assert_select("#checklist_missing_panel .count-badge", text: "1")
    assert_select(".checklist a", count: 0)
  end

  def test_checklist_logged_out_requires_login_for_other_requests
    project = projects(:one_genus_two_species_project)
    [
      {},
      { user_id: users(:rolf).id },
      { project_id: project.id, location_id: locations(:albion).id },
      { project_id: project.id, sub_locations: "1" },
      { project_id: "#{project.id}x" },
      { project_id: { x: project.id } },
      { project_id: [project.id] },
      { species_list_id: species_lists(:first_species_list).id,
        project_id: project.id }
    ].each do |params|
      get(:index, params:)
      assert_redirected_to(new_account_login_path,
                           "Expected login for #{params.inspect}")
    end
  end

  def prove_checklist_content(expect)
    rendered = css_select(".checklist a").text
    # Match against the rendered display_name, not the raw text_name --
    # textile processing can change the text (e.g. curly quotes).
    missing_names = expect.each_with_object([]) do |taxon, missing|
      taxon_text = Nokogiri::HTML::DocumentFragment.parse(
        taxon.display_name_without_authors.t
      ).text
      next if rendered.include?(taxon_text)

      missing << taxon.text_name
    end

    assert_select(".checklist a", count: expect.size)
    assert_empty(missing_names, "Species List missing #{missing_names}")
  end
end
