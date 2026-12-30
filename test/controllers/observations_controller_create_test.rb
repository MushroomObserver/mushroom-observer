# frozen_string_literal: true

require("test_helper")

class ObservationsControllerCreateTest < FunctionalTestCase
  include ActiveJob::TestHelper

  tests ObservationsController

  def modified_generic_params(params, user)
    params[:observation] = sample_obs_fields.merge(params[:observation] || {})
    params[:naming][:vote] = { value: "3" }.merge(params[:naming][:vote] || {})
    params[:collection_number] =
      default_collection_number_fields.merge(params[:collection_number] || {})
    params[:herbarium_record] =
      default_herbarium_record_fields.merge(params[:herbarium_record] || {})
    params[:username] = user.login
    params
  end

  def sample_obs_fields
    { place_name: "Right Here, Massachusetts, USA",
      lat: "",
      lng: "",
      alt: "",
      "when(1i)" => "2007",
      "when(2i)" => "10",
      "when(3i)" => "31",
      specimen: "0",
      thumb_image_id: "0" }
  end

  def default_collection_number_fields
    { name: "", number: "" }
  end

  def default_herbarium_record_fields
    { herbarium_name: "", accession_number: "" }
  end

  def location_exists_or_place_name_blank(params, user)
    name = Location.user_format(user, params[:observation][:place_name])
    Location.find_by(name:) || Location.is_unknown?(name) || name.blank?
  end

  # Test constructing observations in various ways (with minimal namings)
  def generic_construct_observation(params, o_num, g_num, n_num, l_num,
                                    user = rolf)
    o_count = Observation.count
    g_count = Naming.count
    n_count = Name.count
    l_count = Location.count
    score   = user.reload.contribution
    params  = modified_generic_params(params, user)
    post_requires_login(:create, params)

    begin
      if o_num.zero?
        assert_unprocessable
      elsif location_exists_or_place_name_blank(params, user)
        # assert_redirected_to(action: :show)
        assert_response(:redirect)
        assert_match(%r{/test.host/obs/\d+\Z}, @response.redirect_url)
      else
        assert_response(:redirect)
        # assert_redirected_to(/#{new_location_path}/)
      end
    rescue Minitest::Assertion => e
      flash = get_last_flash.to_s.dup.sub!(/^(\d)/, "")
      message = "#{e}\n" \
                "Flash messages: (level #{Regexp.last_match(1)})\n" \
                "< #{flash} >\n"
      flunk(message)
    end
    assert_equal(o_count + o_num, Observation.count, "Wrong Observation count")
    assert_equal(g_count + g_num, Naming.count, "Wrong Naming count")
    assert_equal(n_count + n_num, Name.count, "Wrong Name count")
    assert_equal(l_count + l_num, Location.count, "Wrong Location count")
    assert_equal(score + o_num + g_num * 2 + n_num * 10 + l_num * 10,
                 user.reload.contribution,
                 "Wrong User score")
    return unless o_num == 1

    assert_not_equal(
      0,
      @controller.instance_variable_get(:@observation).thumb_image_id,
      "Wrong image id"
    )
  end

  ##############################################################################

  # ------------------------------
  #  Test creating observations.
  # ------------------------------

  # Test "new" observation form.
  def test_create_new_observation
    requires_login(:new)
    assert_form_action(action: :create)
    assert_input_value(:collection_number_name,
                       users(:rolf).legal_name)
    assert_input_value(:collection_number_number, "")
    assert_input_value(:herbarium_record_herbarium_name,
                       users(:rolf).preferred_herbarium_name)
    assert_input_value(:herbarium_record_accession_number, "")
    assert_true(@response.body.include?("Albion, Mendocino Co., California"))
    assert_link_in_html(:create_observation_inat_import_link.l,
                        new_inat_import_path)
    # Naming reasons fields should be present (collapsed until name entered)
    assert_select("input[id^='naming_reasons_'][id$='_check']")
    # Collector field prefilled with the entering user (#4211)
    assert_select("input[name='observation[collector]'][value=?]",
                  users(:rolf).unique_text_name)

    users(:rolf).update(location_format: "scientific")
    get(:new)
    assert_true(@response.body.include?("California, Mendocino Co., Albion"))
  end

  def test_new_with_name
    login
    name = names(:coprinus_comatus)
    get(:new, params: { name: name.text_name })
    assert(@response.body.include?(name.text_name))
  end

  def test_create_log_updated_at
    params = {
      naming: { name: "", vote: { value: "" } },
      user: rolf,
      observation: { place_name: locations.first.name }
    }

    users(:rolf).login
    post_requires_login(:create, params)

    assert_kind_of(Time, Observation.last.log_updated_at,
                   "Observation should have log_updated_at time")
  end

  # Arriving from a field slip leaves Collector blank: the person at the
  # keyboard is usually a foray recorder entering someone else's
  # collection, and a blank collector on a field-slip observation renders
  # as "Entered by:" alone rather than falsely naming them. See #3283.
  def test_new_from_field_slip_leaves_collector_blank
    login("rolf")

    get(:new, params: { field_code: field_slips(:field_slip_no_obs).code })

    assert_select("input[name='observation[collector]']")
    assert_select("input[name='observation[collector]'][value=?]",
                  users(:rolf).unique_text_name, count: 0)
  end

  # Arriving with a field code defaults Locality the way the field slip
  # form does: the project's own location outranks the user's last
  # observation, because a forayer who has travelled to the site hasn't
  # entered anything there yet. See #4907.
  def test_new_from_field_slip_prefers_project_location
    project = projects(:current_project)
    user = users(:mary)
    assert_equal(locations(:burbank), project.location)
    assert_empty(FieldSlip.where(user: user, project: project),
                 "Test needs a user with no prior slip in this project")

    # Park the user's last observation elsewhere, so only the precedence
    # rule can put the project's location on the form.
    Observation.recent_by_user(user).last.
      update_columns(location_id: locations(:albion).id)

    login("mary")
    get(:new, params: { field_code: "#{project.field_slip_prefix}-9999" })

    assert_equal(project.location, assigns(:observation).location)
  end

  # Entered after the event, a slip's observation is dated into the
  # project's dates rather than to the day it was typed in.
  def test_new_from_field_slip_after_event_dates_into_project
    project = projects(:current_project)
    project.update_columns(start_date: 10.days.ago.to_date,
                           end_date: 5.days.ago.to_date)

    login("mary")
    get(:new, params: { field_code: "#{project.field_slip_prefix}-9998" })

    assert_equal(project.end_date, assigns(:observation).when)
  end

  # During the event, the last-observation default stands: a user
  # entering yesterday's collections keeps yesterday's date.
  def test_new_from_field_slip_during_event_keeps_last_observation_date
    project = projects(:current_project)
    last = Observation.recent_by_user(users(:mary)).last
    last.update_columns(when: 3.days.ago.to_date, created_at: Time.zone.now)

    login("mary")
    get(:new, params: { field_code: "#{project.field_slip_prefix}-9997" })

    assert_equal(3.days.ago.to_date, assigns(:observation).when)
  end

  # A field code with surrounding whitespace and mixed case still resolves
  # the existing slip's project onto the new observation --
  # add_field_slip_project normalizes the code the same way
  # field_slip_for_code does (#5199, #5210).
  def test_new_from_field_slip_adds_project_case_and_space_insensitively
    slip = field_slips(:field_slip_no_obs)
    project = slip.project
    assert(project.member?(users(:mary)),
           "Test needs a member of the slip's project")

    login("mary")
    get(:new, params: { field_code: "  #{slip.code.downcase}  " })

    assert_includes(assigns(:observation).project_ids, project.id,
                    "whitespace/mixed-case code should still add the project")
  end

  # Without a field code the plain last-observation default still applies.
  def test_new_without_field_slip_keeps_last_observation_location
    user = users(:rolf)
    last = Observation.recent_by_user(user).last
    assert_not_nil(last&.location, "Test needs a located last observation")

    login("rolf")
    get(:new)

    assert_equal(last.location, assigns(:observation).location)
  end

  # The field slip form's "Add Images" / "Create Observation" redirects
  # carry a resolved place_name, which `check_location` turns back into
  # the Location rather than leaving as free text.
  def test_new_with_place_name_param_resolves_the_location
    location = locations(:albion)

    login("rolf")
    get(:new, params: { place_name: location.name })

    assert_equal(location, assigns(:location))
    assert_select("input[name='observation[place_name]'][value=?]",
                  location.name)
  end

  # A collector carried in from the field-slip form still wins.
  def test_new_from_field_slip_keeps_supplied_collector
    login("rolf")

    get(:new, params: { field_code: field_slips(:field_slip_no_obs).code,
                        collector: "Jane Forager" })

    assert_select("input[name='observation[collector]'][value=?]",
                  "Jane Forager")
  end

  # A project alias typed into Locality or Collector resolves on save.
  # "Walk 1" is not a plausible place name, so this also proves the
  # resolution beats validate_place_name's dubious-name check to the punch.
  def test_create_resolves_project_aliases
    place_alias = project_aliases(:two)  # "Walk 1" -> albion
    user_alias = project_aliases(:one)   # "RS" -> rolf
    slip = field_slips(:field_slip_no_obs)
    assert_equal(place_alias.project, slip.project)

    login("mary")
    post(:create,
         params: { naming: { name: "", vote: { value: "" } },
                   field_code: slip.code,
                   observation: { place_name: place_alias.name,
                                  collector: user_alias.name } })

    obs = assigns(:observation)
    assert_predicate(obs, :persisted?, "alias should not block the save")
    assert_equal(locations(:albion), obs.location)
    assert_equal(rolf.unique_text_name, obs.collector)
    assert_equal(rolf.id, obs.collector_user_id)
  end

  def test_create_links_the_chosen_participant
    andrew = participants(:karwowski_participant)

    login("mary")
    post(:create,
         params: { naming: { name: "", vote: { value: "" } },
                   observation: { place_name: locations.first.name,
                                  collector: andrew.name,
                                  collector_participant_id: andrew.id } })

    obs = assigns(:observation)
    assert_equal([andrew], obs.participants.to_a)
  end

  def test_create_makes_a_participant_for_a_new_collector_name
    login("mary")
    post(:create,
         params: { naming: { name: "", vote: { value: "" } },
                   observation: { place_name: locations.first.name,
                                  collector: "Zelda Newcomer" } })

    created = Participant.find_by(name: "Zelda Newcomer")
    assert_not_nil(created, "Cannot find the new Participant")
    assert_equal([created], assigns(:observation).participants.to_a)
  end

  def test_create_resolves_a_participant_alias
    slip = field_slips(:field_slip_no_obs)
    andrew = participants(:karwowski_participant)
    ProjectAlias.create!(project: slip.project, name: "AK", target: andrew)

    login("mary")
    post(:create,
         params: { naming: { name: "", vote: { value: "" } },
                   field_code: slip.code,
                   observation: { place_name: locations.first.name,
                                  collector: "AK",
                                  notes: { Field_Slip_ID_By: "AK" } } })

    obs = assigns(:observation)
    assert_equal("Andrew Karwowski", obs.collector)
    assert_equal([andrew], obs.observation_participants.collected.
                             map(&:participant))
    assert_equal("Andrew Karwowski", obs.notes[:Field_Slip_ID_By])
  end

  # A stale hidden location_id must not beat the typed alias. The
  # autocompleter clears it client-side, but the form still supports
  # non-JS submission, so the server has to win this on its own.
  def test_alias_beats_stale_location_id
    place_alias = project_aliases(:two)
    slip = field_slips(:field_slip_no_obs)

    login("mary")
    post(:create,
         params: { naming: { name: "", vote: { value: "" } },
                   field_code: slip.code,
                   observation: { place_name: place_alias.name,
                                  location_id: locations(:burbank).id } })

    assert_equal(locations(:albion), assigns(:observation).location)
  end

  # "Id by" resolves through project aliases to a textile user name, the
  # same shape FieldSlipNotesBuilder stores from the slip form, so an
  # observation reads back the same whichever form entered it.
  def test_create_resolves_id_by_note_through_alias
    user_alias = project_aliases(:one) # "RS" -> rolf
    slip = field_slips(:field_slip_no_obs)

    login("mary")
    post(:create,
         params: { naming: { name: "", vote: { value: "" } },
                   field_code: slip.code,
                   observation: {
                     place_name: locations.first.name,
                     notes: { Field_Slip_ID_By: user_alias.name }
                   } })

    assert_equal(rolf.textile_name,
                 assigns(:observation).notes[:Field_Slip_ID_By])
  end

  # Unmatched text stays verbatim — whoever identified a collection is not
  # necessarily an MO user.
  def test_id_by_note_keeps_unmatched_text
    login("mary")
    post(:create,
         params: { naming: { name: "", vote: { value: "" } },
                   observation: {
                     place_name: locations.first.name,
                     notes: { Field_Slip_ID_By: "Some Stranger" }
                   } })

    assert_equal("Some Stranger",
                 assigns(:observation).notes[:Field_Slip_ID_By])
  end

  def test_other_codes_becomes_an_inat_link_when_flagged
    login("mary")
    post(:create,
         params: { naming: { name: "", vote: { value: "" } },
                   inat: "1",
                   observation: { place_name: locations.first.name,
                                  notes: { Other_Codes: "12345" } } })

    assert_equal(FieldSlipNotesBuilder.inat_link("12345"),
                 assigns(:observation).notes[:Other_Codes])
  end

  def test_other_codes_left_alone_when_not_flagged
    login("mary")
    post(:create,
         params: { naming: { name: "", vote: { value: "" } },
                   observation: { place_name: locations.first.name,
                                  notes: { Other_Codes: "12345" } } })

    assert_equal("12345", assigns(:observation).notes[:Other_Codes])
  end

  # Editing a saved observation with the box still ticked must not wrap a
  # link inside another link.
  def test_other_codes_link_is_not_wrapped_twice
    already = FieldSlipNotesBuilder.inat_link("12345")

    login("mary")
    post(:create,
         params: { naming: { name: "", vote: { value: "" } },
                   inat: "1",
                   observation: { place_name: locations.first.name,
                                  notes: { Other_Codes: already } } })

    assert_equal(already, assigns(:observation).notes[:Other_Codes])
  end

  # Two targeted projects defining the same alias: newest wins, loudly.
  def test_ambiguous_project_alias_warns_and_prefers_newest
    place_alias = project_aliases(:two) # "Walk 1" -> albion, eol_project
    other = projects(:bolete_project)
    ProjectAlias.create!(project: other, target: locations(:burbank),
                         name: place_alias.name)
    slip = field_slips(:field_slip_no_obs)

    login("mary")
    post(:create,
         params: { naming: { name: "", vote: { value: "" } },
                   field_code: slip.code,
                   observation: { place_name: place_alias.name,
                                  project_ids: [other.id] } })

    # Naming the resolved value is the point — the user has to be able to
    # see whether the winner is the one they meant.
    flash = get_last_flash.to_s
    assert_includes(flash, locations(:burbank).format_name)
    assert_includes(flash, place_alias.name)
    assert_includes(flash, other.title)
    assert_equal(locations(:burbank), assigns(:observation).location,
                 "most recently updated alias should win")
    assert_flash_warning
  end

  def test_create_observation_with_explicit_collector
    params = {
      naming: { name: "", vote: { value: "" } },
      user: rolf,
      observation: { place_name: locations.first.name,
                     collector: "Jane Forager" }
    }
    users(:rolf).login
    post_requires_login(:create, params)

    obs = Observation.find_by(collector: "Jane Forager")
    assert_not_nil(obs, "Observation with explicit collector not created")
    assert_nil(obs.collector_user_id, "Free-text collector should have no FK")
    assert(obs.collector_differs_from_creator?)
  end

  def test_create_observation_collector_defaults_to_creator
    params = {
      naming: { name: "", vote: { value: "" } },
      user: rolf,
      observation: { place_name: locations.first.name,
                     collector: rolf.unique_text_name }
    }
    users(:rolf).login
    post_requires_login(:create, params)

    obs = Observation.find_by(collector: rolf.unique_text_name, user: rolf)
    assert_not_nil(obs, "Observation not created")
    assert_equal(rolf.id, obs.collector_user_id)
    assert_not(obs.collector_differs_from_creator?)
  end

  def test_create_observation_without_scientific_name
    params = { user: rolf,
               observation: { place_name: locations.first.name } }
    fungi = names(:fungi)

    post_requires_login(:create, params)

    assert_flash_success(
      on_fail: "Omitting Scientific Name should not cause flash error " \
               "or warning."
    )
    assert_equal(
      fungi, Observation.last.name,
      "Observation should be id'd as `Fungi` if user omits Scientific Name."
    )
  end

  def test_create_observation_with_unrecognized_name
    text_name = "Elfin saddle"
    params = { naming: { name: text_name },
               user: rolf,
               observation: { place_name: locations.first.name } }
    post_requires_login(:create, params)

    assert_select("div[id='name_messages']",
                  /MO does not recognize the name.*#{text_name}/)
  end

  def test_construct_observation_approved_place_name
    where = "Albion, California, USA"
    generic_construct_observation(
      { observation: { place_name: where },
        naming: { name: "Coprinus comatus" },
        approved_place_name: "" },
      1, 1, 0, 0
    )
    obs = assigns(:observation)
    assert_equal(where, obs.place_name)
    assert_equal("mo_website", obs.source)
  end

  def test_create_observation_with_field_slip
    generic_construct_observation(
      { observation: { specimen: "1" },
        field_code: field_slips(:field_slip_no_obs).code,
        naming: { name: "Coprinus comatus" } },
      1, 1, 0, 0
    )
    obs = assigns(:observation)
    assert(obs.specimen)
    assert(obs.field_slip.present?)
  end

  # A brand-new field code (no slip yet) is created lazily when the
  # observation is saved — with its project (from the code prefix) and an
  # occurrence. This is what lets the field-slip "add images" flow defer
  # slip creation until the observation exists, avoiding orphans.
  def test_create_observation_creates_new_field_slip_with_project
    code = "OPEN-77777"
    assert_nil(FieldSlip.find_by(code: code))

    generic_construct_observation(
      { observation: { specimen: "1" },
        field_code: code,
        naming: { name: "Coprinus comatus" } },
      1, 1, 0, 0
    )
    obs = assigns(:observation)
    slip = FieldSlip.find_by(code: code)

    assert_not_nil(slip, "field slip created on observation save")
    assert_equal(projects(:open_membership_project), slip.project)
    assert_not_nil(obs.occurrence)
    assert_equal(slip, obs.field_slip)
  end

  # has_specimen is a cache on the occurrence. The observation is saved
  # with specimen: true *before* the occurrence exists, so the
  # saved_change_to_specimen? hook can't fire — assign_field_slip has to
  # recompute it or the cache stays false until the nightly repair job.
  def test_create_observation_with_field_slip_sets_occurrence_has_specimen
    generic_construct_observation(
      { observation: { specimen: "1" },
        field_code: "OPEN-77778",
        naming: { name: "Coprinus comatus" } },
      1, 1, 0, 0
    )
    obs = assigns(:observation)

    assert(obs.occurrence.has_specimen,
           "occurrence has_specimen cache must be recomputed on attach")
  end

  # An occurrence caps at Occurrence::MAX_OBSERVATIONS. The cap's model
  # validation is `on: :update` for Occurrence, so attaching (which
  # updates the Observation) slips past it without an explicit check.
  # Rejected before the save, so nothing is written at all.
  def test_create_observation_with_full_field_slip
    slip = field_slips(:field_slip_one)
    occ = slip.occurrence
    fill_occurrence_to_capacity(occ)

    generic_construct_observation(
      { observation: { specimen: "1" },
        field_code: slip.code,
        naming: { name: "Coprinus comatus" } },
      0, 0, 0, 0
    )

    assert_flash_error
    assert_equal(Occurrence::MAX_OBSERVATIONS, occ.reload.observations.count)
  end

  # A printed prefix is an invitation: using a slip for an
  # open-membership project enrolls the user and puts the observation in
  # the project, the way the field slip form has always done.
  def test_create_with_open_project_slip_joins_and_adds
    project = projects(:open_membership_project)
    user = users(:mary)
    assert(project.can_join?(user), "Test needs a joinable non-member")

    login("mary")
    post(:create,
         params: { naming: { name: "", vote: { value: "" } },
                   field_code: "#{project.field_slip_prefix}-70001",
                   observation: { place_name: locations.first.name } })
    obs = assigns(:observation)

    assert(project.reload.member?(user), "slip should enroll the user")
    assert_includes(project.observations, obs)
  end

  # The one blocking case: an existing slip in a project the user can
  # neither join nor belong to. The observation still saves — just
  # without the code — so nothing they typed is lost.
  def test_create_with_closed_project_slip_saves_without_the_code
    slip = field_slips(:field_slip_falmouth_one)
    project = slip.project
    user = users(:mary)
    assert_not(project.member?(user), "Test needs a non-member")
    assert_not(project.can_join?(user), "Test needs a closed project")

    login("mary")
    post(:create,
         params: { naming: { name: "", vote: { value: "" } },
                   field_code: slip.code,
                   observation: { place_name: locations.first.name } })
    obs = assigns(:observation)

    assert_predicate(obs, :persisted?, "observation must still save")
    assert_nil(obs.field_slip, "barred code must not attach")
    assert_not_includes(project.reload.observations, obs)
    # Captured before the assertion below, which consumes the flash.
    # The message has to be actionable, not just an explanation.
    assert_includes(get_last_flash.to_s,
                    new_project_admin_request_path(project_id: project.id))
    assert_flash_warning
  end

  # `where.not(occurrence_id: occ.id)` would drop the unattached rows —
  # SQL `NULL != x` is NULL, not true — so select them explicitly.
  def fill_occurrence_to_capacity(occ)
    needed = Occurrence::MAX_OBSERVATIONS - occ.observations.count
    Observation.where(occurrence_id: nil).limit(needed).
      each { |o| o.update!(occurrence: occ) }
    assert_equal(Occurrence::MAX_OBSERVATIONS, occ.reload.observations.count)
  end

  # An invalid code now blocks the save and re-renders the form, rather
  # than creating the observation and warning after the fact — the user
  # gets their input back and can fix the code. See #4932.
  def test_create_observation_with_invalid_field_slip
    generic_construct_observation(
      { observation: { specimen: "1" },
        field_code: "12345", # digits-only fails FieldSlip validation
        naming: { name: "Coprinus comatus" } },
      0, 0, 0, 0
    )

    assert_flash_error
    assert_nil(FieldSlip.find_by(code: "12345"),
               "Invalid code must not create a field slip")
  end

  # update_field_slip lives in the shared FieldSlips concern. It used to be
  # defined in both Create and EditAndUpdate, where the later include
  # silently shadowed the other. Pin the owner so a same-named method
  # (re)introduced in another included module fails loudly here instead of
  # quietly winning the module-resolution race again.
  def test_update_field_slip_is_not_shadowed
    assert_equal(
      ObservationsController::FieldSlips,
      ObservationsController.instance_method(:update_field_slip).owner
    )
  end

  def test_create_observation_with_collection_number
    generic_construct_observation(
      { observation: { specimen: "1" },
        collection_number: { name: "Billy Bob", number: "17-034" },
        naming: { name: "Coprinus comatus" } },
      1, 1, 0, 0
    )
    obs = assigns(:observation)
    assert(obs.specimen)
    assert(obs.collection_numbers.one?)
  end

  def test_create_observation_with_used_collection_number
    generic_construct_observation(
      { observation: { specimen: "1" },
        collection_number: { name: "Rolf Singer", number: "1" },
        naming: { name: "Coprinus comatus" } },
      1, 1, 0, 0
    )
    obs = assigns(:observation)
    assert(obs.specimen)
    assert(obs.collection_numbers.one?)
    assert_flash_warning
  end

  def test_create_observation_has_specimen_and_collector_but_no_number
    generic_construct_observation(
      { observation: { specimen: "1" },
        collection_number: { name: "Rolf Singer", number: "" },
        naming: { name: "Coprinus comatus" } },
      1, 1, 0, 0
    )
    obs = assigns(:observation)
    assert(obs.specimen)
    assert_empty(obs.collection_numbers)
  end

  def test_create_observation_with_collection_number_but_no_specimen
    generic_construct_observation(
      { collection_number: { name: "Rolf Singer", number: "3141" },
        naming: { name: "Coprinus comatus" } },
      1, 1, 0, 0
    )
    obs = assigns(:observation)
    assert_not(obs.specimen)
    assert_empty(obs.collection_numbers)
  end

  def test_create_observation_with_collection_number_but_no_collector
    generic_construct_observation(
      { observation: { specimen: "1" },
        collection_number: { name: "", number: "27-18A.2" },
        naming: { name: "Coprinus comatus" } },
      1, 1, 0, 0
    )
    obs = assigns(:observation)
    assert(obs.specimen)
    assert(obs.collection_numbers.one?)
    col_num = obs.collection_numbers.first
    assert_equal(rolf.legal_name, col_num.name)
    assert_equal("27-18A.2", col_num.number)
  end

  def test_create_observation_with_herbarium_record
    generic_construct_observation(
      { observation: { specimen: "1" },
        herbarium_record: {
          herbarium_name: herbaria(:nybg_herbarium).autocomplete_name,
          accession_number: "1234"
        },
        naming: { name: "Coprinus comatus" } },
      1, 1, 0, 0
    )
    obs = assigns(:observation)
    assert(obs.specimen)
    assert(obs.herbarium_records.one?)
  end

  def test_create_observation_with_herbarium_record_owned_by_someone_else
    generic_construct_observation(
      { observation: { specimen: "1" },
        herbarium_record: {
          herbarium_name: herbaria(:fundis_herbarium).autocomplete_name,
          accession_number: "314159"
        },
        naming: { name: "Coprinus comatus" } },
      1, 1, 0, 0, dick
    )
    obs = assigns(:observation)
    assert(obs.specimen)
    assert_equal(0, obs.herbarium_records.count)
  end

  def test_create_observation_with_herbarium_duplicate_label
    generic_construct_observation(
      { observation: { specimen: "1" },
        herbarium_record: {
          herbarium_name: herbaria(:nybg_herbarium).autocomplete_name,
          accession_number: "1234"
        },
        naming: { name: "Cortinarius sp." } },
      0, 0, 0, 0
    )
    assert_input_value(:herbarium_record_herbarium_name,
                       "NY - The New York Botanical Garden")
    assert_input_value(:herbarium_record_accession_number, "1234")
  end

  def test_create_observation_with_herbarium_no_id
    name = "Coprinus comatus"
    generic_construct_observation(
      { observation: { specimen: "1" },
        herbarium_record: {
          herbarium_name: herbaria(:nybg_herbarium).autocomplete_name,
          accession_number: ""
        },
        naming: { name: name } },
      1, 1, 0, 0
    )
    obs = assigns(:observation)
    assert_true(obs.specimen)
    assert_equal(0, obs.herbarium_records.count)
  end

  def test_create_observation_with_herbarium_but_no_specimen
    generic_construct_observation(
      { herbarium_record: {
          herbarium_name: herbaria(:nybg_herbarium).autocomplete_name,
          accession_number: "1234"
        },
        naming: { name: "Coprinus comatus" } },
      1, 1, 0, 0
    )
    obs = assigns(:observation)
    assert_not(obs.specimen)
    assert(obs.herbarium_records.none?)
  end

  def test_create_observation_with_new_nonpersonal_herbarium
    generic_construct_observation(
      { observation: { specimen: "1" },
        herbarium_record: { herbarium_name: "A Brand New Herbarium",
                            accession_number: "" },
        naming: { name: "Coprinus comatus" } },
      1, 1, 0, 0
    )
    obs = assigns(:observation)
    assert(obs.specimen)
    assert_empty(obs.herbarium_records)
  end

  def test_create_observation_with_new_personal_herbarium
    generic_construct_observation(
      { observation: { specimen: "1" },
        herbarium_record: { herbarium_name: katrina.personal_herbarium_name,
                            accession_number: "12345" },
        naming: { name: "Coprinus comatus" } },
      1, 1, 0, 0, katrina
    )
    obs = assigns(:observation)
    assert(obs.specimen)
    assert_equal(1, obs.herbarium_records.count)
    assert_not_empty(obs.herbarium_records)
    herbarium_record = obs.herbarium_records.first
    herbarium = herbarium_record.herbarium
    assert(herbarium.curator?(katrina))
    assert(herbarium.name.include?("Katrina"))
  end

  def test_create_simple_observation_with_approved_unique_name
    where = "Simple, Massachusetts, USA"
    generic_construct_observation(
      { observation: { place_name: where, thumb_image_id: "0" },
        naming: { name: "Coprinus comatus" } },
      1, 1, 0, 0
    )
    obs = assigns(:observation)
    nam = assigns(:naming)
    assert_equal(where, obs.where)
    assert_equal(names(:coprinus_comatus).id, nam.name_id)
    assert_equal("2.03659",
                 format("%<vote_cache>.5f", vote_cache: obs.reload.vote_cache))
    assert_not_nil(obs.rss_log)
    # This was getting set to zero instead of nil if no images were uploaded
    # when obs was created.
    assert_nil(obs.thumb_image_id)
  end

  def test_create_simple_observation_of_unknown_taxon
    where = "Unknown, Massachusetts, USA"
    generic_construct_observation(
      { observation: { place_name: where }, naming: { name: "Unknown" } },
      1, 0, 0, 0
    )
    obs = assigns(:observation)
    assert_equal(where, obs.where) # Make sure it's the right observation
    assert_not_nil(obs.rss_log)
  end

  def test_create_observation_with_new_name
    generic_construct_observation(
      { naming: { name: "New name" } }, 0, 0, 0, 0
    )
  end

  def test_create_observation_with_approved_new_name
    # Test an observation creation with an approved new name
    generic_construct_observation(
      { naming: { name: "Argus arg-arg" }, approved_name: "Argus arg-arg" },
      1, 1, 2, 0
    )
  end

  def test_create_observation_with_approved_name_and_extra_space
    generic_construct_observation(
      { naming: { name: "Another new-name  " },
        approved_name: "Another new-name  " },
      1, 1, 2, 0
    )
  end

  def test_create_observation_with_approved_section
    # (This is now supported nominally)
    # (Use Macrocybe because it already exists and has an author.
    # That way we know it is actually creating a name for this section.)
    generic_construct_observation(
      { naming: { name: "Macrocybe section Fakesection" },
        approved_name: "Macrocybe section Fakesection" },
      1, 1, 1, 0
    )
  end

  def test_create_observation_with_approved_junk_name
    generic_construct_observation(
      { naming: { name: "This is a bunch of junk" },
        approved_name: "This is a bunch of junk" },
      0, 0, 0, 0
    )
  end

  def test_create_observation_with_multiple_name_matches
    generic_construct_observation(
      { naming: { name: "Amanita baccata" } },
      0, 0, 0, 0
    )
  end

  def test_create_observation_choosing_one_of_multiple_name_matches
    generic_construct_observation(
      { naming: { name: "Amanita baccata" },
        chosen_name: { name_id: names(:amanita_baccata_arora).id } },
      1, 1, 0, 0
    )
  end

  def test_create_observation_choosing_deprecated_one_of_multiple_name_matches
    generic_construct_observation(
      { naming: { name: names(:pluteus_petasatus_deprecated).text_name } },
      1, 1, 0, 0
    )
    nam = assigns(:naming)
    assert_equal(names(:pluteus_petasatus_approved).id, nam.name_id)
  end

  def test_create_observation_with_deprecated_name
    generic_construct_observation(
      { naming: { name: "Lactarius subalpinus" } },
      0, 0, 0, 0
    )
  end

  def test_create_observation_with_chosen_approved_synonym_of_deprecated_name
    generic_construct_observation(
      { naming: { name: "Lactarius subalpinus" },
        approved_name: "Lactarius subalpinus",
        chosen_name: { name_id: names(:lactarius_alpinus).id } },
      1, 1, 0, 0
    )
    nam = assigns(:naming)
    assert_equal(nam.name, names(:lactarius_alpinus))
  end

  def test_create_observation_with_approved_deprecated_name
    generic_construct_observation(
      { naming: { name: "Lactarius subalpinus" },
        approved_name: "Lactarius subalpinus",
        chosen_name: {} },
      1, 1, 0, 0
    )
    nam = assigns(:naming)
    assert_equal(nam.name, names(:lactarius_subalpinus))
  end

  def test_create_observation_with_approved_new_species
    # Test an observation creation with an approved new name
    Name.find_by(text_name: "Agaricus").destroy
    generic_construct_observation(
      { naming: { name: "Agaricus novus" },
        approved_name: "Agaricus novus" },
      1, 1, 2, 0
    )
    name = Name.find_by(text_name: "Agaricus novus")
    assert(name)
    assert_equal("Agaricus novus", name.text_name)
  end

  def test_create_observation_that_generates_email
    name = names(:agaricus_campestris)
    name_trackers = NameTracker.where(name: name)
    assert_equal(2, name_trackers.length,
                 "Should be 2 name name_trackers for name ##{name.id}")
    assert(name_trackers.map(&:user).include?(mary))
    mary.update(no_emails: true)

    where = "Simple, Massachusetts, USA"
    # One tracker has no_emails, so only 1 email should be enqueued
    assert_enqueued_jobs(1) do
      generic_construct_observation(
        { observation: { place_name: where },
          naming: { name: name.text_name } },
        1, 1, 0, 0
      )
    end
    obs = assigns(:observation)
    nam = assigns(:naming)

    assert_equal(where, obs.where) # Make sure it's the right observation
    assert_equal(name.id, nam.name_id) # Make sure it's the right name
    assert_not_nil(obs.rss_log)
  end

  def test_create_observation_with_unknown_decimal_geolocation_and_unknown_name
    # cannot use 0,0 because that's inside loc_edited_by_katrina
    lat = 3.0
    lng = 0.0
    earth = Location.unknown
    locs = Location.contains_point(lat: lat, lng: lng)
    assert_equal(1, locs.length,
                 "Test needs lat/lng outside all locations except Earth")
    assert_equal(earth, locs.first)

    generic_construct_observation(
      { observation: { place_name: "", lat: lat, lng: lng },
        naming: { name: "Unknown" } },
      1, 0, 0, 0
    )
    obs = assigns(:observation)

    assert_equal(lat.to_s, obs.lat.to_s)
    assert_equal(lng.to_s, obs.lng.to_s)
    assert_objs_equal(earth, obs.location)
    assert_not_nil(obs.rss_log)
  end

  def test_create_observation_with_known_decimal_geolocation_and_unknown_name
    burbank = locations(:burbank)
    lat = burbank.center_lat
    lng = burbank.center_lng

    generic_construct_observation(
      { observation: { place_name: "", lat: lat, lng: lng },
        naming: { name: "Unknown" } },
      1, 0, 0, 0
    )

    obs = assigns(:observation)
    assert_equal(lat.to_s, obs.lat.to_s)
    assert_equal(lng.to_s, obs.lng.to_s)
    assert_objs_equal(
      locations(:burbank), obs.location,
      "It should use smallest Location containing lat/lng " \
      "even if user leaves Where blank or uses the unknown Location"
    )
    assert_not_nil(obs.rss_log)
  end

  def test_create_observation_with_dms_geolocation_and_unknown_name
    lat2 = "34°9’43.92”N"
    lng2 = "118°21′7.56″W"
    generic_construct_observation(
      { observation: { place_name: "", lat: lat2, lng: lng2 },
        naming: { name: "Unknown" } },
      1, 0, 0, 0
    )
    obs = assigns(:observation)

    assert_equal("34.1622", obs.lat.to_s)
    assert_equal("-118.3521", obs.lng.to_s)
    assert_objs_equal(
      locations(:burbank), obs.location,
      "It should use smallest Location containing lat/lng " \
      "even if user leaves Where blank or uses the unknown Location"
    )
    assert_not_nil(obs.rss_log)
  end

  def test_create_observation_with_empty_geolocation_and_location
    # Make sure it doesn't accept no location AND no lat/long.
    generic_construct_observation(
      { observation: { place_name: "", lat: "", lng: "" },
        naming: { name: "Unknown" } },
      0, 0, 0, 0
    )
  end

  def test_create_observations_with_unknown_location_and_empty_geolocation
    # But create observation if explicitly tell it "unknown" location.
    generic_construct_observation(
      { observation: { place_name: "Earth", lat: "", lng: "" },
        naming: { name: "Unknown" } },
      1, 0, 0, 0
    )
  end

  def test_create_observation_with_various_altitude_formats
    [
      ["500",     500],
      ["500m",    500],
      ["500 ft.", 152],
      [" 500' ", 152]
    ].each do |input, output|
      where = "Unknown, Massachusetts, USA"

      generic_construct_observation(
        { observation: { place_name: where, alt: input },
          naming: { name: "Unknown" } },
        1, 0, 0, 0
      )
      obs = assigns(:observation)

      assert_equal(output, obs.alt)
      assert_equal(where, obs.where) # Make sure it's the right observation
      assert_not_nil(obs.rss_log)
    end
  end

  def test_create_observation_creating_class
    generic_construct_observation(
      { observation: { place_name: "Earth", lat: "", lng: "" },
        naming: { name: "Lecanoromycetes L." },
        approved_name: "Lecanoromycetes L." },
      1, 1, 1, 0
    )
    name = Name.last
    assert_equal("Lecanoromycetes", name.text_name)
    assert_equal("L.", name.author)
    assert_equal("Class", name.rank)
  end

  def test_create_observation_creating_family
    params = {
      observation: { place_name: "Earth", lat: "", lng: "" },
      naming: { name: "Acarosporaceae" },
      approved_name: "Acarosporaceae"
    }
    o_num = 1
    g_num = 1
    n_num = 1
    user = rolf
    o_count = Observation.count
    g_count = Naming.count
    n_count = Name.count
    score   = user.reload.contribution
    params  = modified_generic_params(params, user)

    post_requires_login(:create, params)
    name = Name.last

    # assert_redirected_to(action: :show)
    assert_response(:redirect)
    assert_match(%r{/test.host/obs/\d+\Z}, @response.redirect_url)
    assert_equal(o_count + o_num, Observation.count, "Wrong Observation count")
    assert_equal(g_count + g_num, Naming.count, "Wrong Naming count")
    assert_equal(n_count + n_num, Name.count, "Wrong Name count")
    assert_equal(score + o_num + g_num * 2 + n_num * 10,
                 user.reload.contribution,
                 "Wrong User score")
    assert_not_equal(
      0,
      @controller.instance_variable_get(:@observation).thumb_image_id,
      "Wrong image id"
    )
    assert_equal("Acarosporaceae", name.text_name)
    assert_equal("Family", name.rank)
  end

  def test_create_observation_creating_group
    generic_construct_observation(
      { observation: { place_name: "Earth", lat: "", lng: "" },
        naming: { name: "Morchella elata group" },
        approved_name: "Morchella elata group" },
      1, 1, 2, 0
    )
    name = Name.last
    assert_equal("Morchella elata group", name.text_name)
    assert_equal("", name.author)
    assert_equal("Group", name.rank)
  end

  def test_prevent_creation_of_species_under_deprecated_genus
    login(katrina.login)
    cladonia = Name.find_or_create_name_and_parents(katrina, "Cladonia").last
    cladonia.save!
    cladonia_picta = Name.find_or_create_name_and_parents(katrina,
                                                          "Cladonia picta").last
    cladonia_picta.save!
    cladina = Name.find_or_create_name_and_parents(katrina, "Cladina").last
    cladina.change_deprecated(true)
    cladina.save!
    cladina.merge_synonyms(cladonia)

    generic_construct_observation(
      { observation: { place_name: "Earth" },
        naming: { name: "Cladina pictum" } },
      0, 0, 0, 0, roy
    )
    assert_names_equal(cladina, assigns(:parent_deprecated))
    assert_obj_arrays_equal([cladonia_picta], assigns(:valid_names))

    generic_construct_observation(
      { observation: { place_name: "Earth" },
        naming: { name: "Cladina pictum" },
        approved_name: "Cladina pictum" },
      1, 1, 1, 0, roy
    )

    name = Name.last
    assert_equal("Cladina pictum", name.text_name)
    assert_true(name.deprecated)
  end

  # The ones that should pass here now need to match fixtures, in order to
  # generate a location_id, or they will be rejected.
  def test_construct_observation_dubious_place_names
    # Location box necessary for new locations (these are all non-fixtures).
    params = {
      naming: { name: "Unknown" },
      location: { north: 35, south: 34, east: -117, west: -118 }
    }
    # Test a reversed name with a scientific user
    where = "USA, Massachusetts, Reversed"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      1, 0, 0, 1, roy
    )

    # Test missing space.
    where = "Reversible, Massachusetts,USA"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      0, 0, 0, 0
    )
    # (This is accepted now for some reason.)
    where = "USA,Massachusetts, Reversible"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      1, 0, 0, 1, roy
    )

    # Test a bogus country name
    where = "Bogus, Massachusetts, UAS"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      0, 0, 0, 0
    )
    where = "UAS, Massachusetts, Bogus"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      0, 0, 0, 0, roy
    )

    # Test a bad state name
    where = "Bad State Name, USA"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      0, 0, 0, 0
    )
    where = "USA, Bad State Name"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      0, 0, 0, 0, roy
    )

    # Test mix of city and county
    where = "Burbank, Los Angeles Co., California, USA"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      1, 0, 0, 1
    )
    # Location should now already exist (because of the above).
    where = "USA, California, Los Angeles Co., Burbank"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      1, 0, 0, 0, roy
    )

    # Test mix of city and county
    where = "Falmouth, Barnstable Co., Massachusetts, USA"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      1, 0, 0, 1
    )
    # Location should now already exist (because of the above).
    where = "USA, Massachusetts, Barnstable Co., Falmouth"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      1, 0, 0, 0, roy
    )

    # Test some bad terms
    where = "Some County, Ohio, USA"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      0, 0, 0, 0
    )
    where = "Old Rd, Ohio, USA"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      0, 0, 0, 0
    )
    where = "Old Rd., Ohio, USA"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      1, 0, 0, 1
    )

    # Test some acceptable additions
    where = "near Burbank, Southern California, USA"
    generic_construct_observation(
      params.merge({ observation: { place_name: where, location_id: -1 } }),
      1, 0, 0, 1
    )
  end

  # Regression: validate_place_name never passed `approved:` to
  # Location.dubious_reasons_for, so resubmitting an unchanged dubious
  # place_name -- the flow form_observations_dubious_help tells the user
  # to use ("Click 'Create' to use this location name") -- looped
  # forever instead of accepting it.
  def test_construct_observation_dubious_place_name_approved
    where = "Bogus, Massachusetts, UAS"
    params = {
      naming: { name: "Unknown" },
      location: { north: 35, south: 34, east: -117, west: -118 },
      observation: { place_name: where, location_id: -1 }
    }

    # First submission: dubious, rejected, nothing created.
    generic_construct_observation(params, 0, 0, 0, 0)

    # Resubmission with approved_where matching the unchanged
    # place_name: the dubious check is skipped, observation is created.
    generic_construct_observation(
      params.merge(approved_where: where), 1, 0, 0, 1
    )
  end

  def test_name_resolution
    login("rolf")

    params = {
      observation: {
        when: Time.zone.now,
        place_name: "Somewhere, Massachusetts, USA",
        specimen: "0",
        thumb_image_id: "0"
      },
      naming: {
        vote: { value: "3" }
      }
    }
    expected_page = new_location_path

    # Can we create observation with existing genus?
    agaricus = names(:agaricus)
    params[:naming][:name] = "Agaricus"
    params[:approved_name] = nil
    post(:create, params: params)
    # assert_template(action: expected_page)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(agaricus.id, assigns(:observation).reload.name_id)

    params[:naming][:name] = "Agaricus sp"
    params[:approved_name] = nil
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(agaricus.id, assigns(:observation).reload.name_id)

    params[:naming][:name] = "Agaricus sp."
    params[:approved_name] = nil
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(agaricus.id, assigns(:observation).reload.name_id)

    # Can we create observation with genus and add author?
    params[:naming][:name] = "Agaricus Author"
    params[:approved_name] = "Agaricus Author"
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(agaricus.id, assigns(:observation).reload.name_id)
    assert_equal("Agaricus Author", agaricus.reload.search_name)
    agaricus.author = nil
    agaricus.search_name = "Agaricus"
    agaricus.save

    params[:naming][:name] = "Agaricus sp Author"
    params[:approved_name] = "Agaricus sp Author"
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(agaricus.id, assigns(:observation).reload.name_id)
    assert_equal("Agaricus Author", agaricus.reload.search_name)
    agaricus.author = nil
    agaricus.search_name = "Agaricus"
    agaricus.save

    params[:naming][:name] = "Agaricus sp. Author"
    params[:approved_name] = "Agaricus sp. Author"
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(agaricus.id, assigns(:observation).reload.name_id)
    assert_equal("Agaricus Author", agaricus.reload.search_name)

    # Can we create observation with genus specifying author?
    params[:naming][:name] = "Agaricus Author"
    params[:approved_name] = nil
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(agaricus.id, assigns(:observation).reload.name_id)

    params[:naming][:name] = "Agaricus sp Author"
    params[:approved_name] = nil
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(agaricus.id, assigns(:observation).reload.name_id)

    params[:naming][:name] = "Agaricus sp. Author"
    params[:approved_name] = nil
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(agaricus.id, assigns(:observation).reload.name_id)

    # Can we create observation with deprecated genus?
    psalliota = names(:psalliota)
    params[:naming][:name] = "Psalliota"
    params[:approved_name] = "Psalliota"
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(psalliota.id, assigns(:observation).reload.name_id)

    params[:naming][:name] = "Psalliota sp"
    params[:approved_name] = "Psalliota sp"
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(psalliota.id, assigns(:observation).reload.name_id)

    params[:naming][:name] = "Psalliota sp."
    params[:approved_name] = "Psalliota sp."
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(psalliota.id, assigns(:observation).reload.name_id)

    # Can we create observation with deprecated genus, adding author?
    params[:naming][:name] = "Psalliota Author"
    params[:approved_name] = "Psalliota Author"
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(psalliota.id, assigns(:observation).reload.name_id)
    assert_equal("Psalliota Author", psalliota.reload.search_name)
    psalliota.author = nil
    psalliota.search_name = "Psalliota"
    psalliota.save

    params[:naming][:name] = "Psalliota sp Author"
    params[:approved_name] = "Psalliota sp Author"
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(psalliota.id, assigns(:observation).reload.name_id)
    assert_equal("Psalliota Author", psalliota.reload.search_name)
    psalliota.author = nil
    psalliota.search_name = "Psalliota"
    psalliota.save

    params[:naming][:name] = "Psalliota sp. Author"
    params[:approved_name] = "Psalliota sp. Author"
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal(psalliota.id, assigns(:observation).reload.name_id)
    assert_equal("Psalliota Author", psalliota.reload.search_name)

    # Can we create new quoted genus?
    params[:naming][:name] = '"One"'
    params[:approved_name] = '"One"'
    post(:create, params: params)
    # assert_template(controller: :observations, action: expected_page)
    assert_redirected_to(/#{expected_page}/)
    assert_equal("Gen. 'One'", assigns(:observation).reload.name.text_name)
    assert_equal("Gen. 'One'", assigns(:observation).name.search_name)

    params[:naming][:name] = "'Two' sp"
    params[:approved_name] = "'Two' sp"
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal("Gen. 'Two'", assigns(:observation).reload.name.text_name)
    assert_equal("Gen. 'Two'", assigns(:observation).name.search_name)

    params[:naming][:name] = "Gen. 'Three' sp."
    params[:approved_name] = "Gen. 'Three' sp."
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal("Gen. 'Three'", assigns(:observation).reload.name.text_name)
    assert_equal("Gen. 'Three'", assigns(:observation).name.search_name)

    params[:naming][:name] = "'One'"
    params[:approved_name] = nil
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal("Gen. 'One'", assigns(:observation).reload.name.text_name)

    params[:naming][:name] = "'One' sp"
    params[:approved_name] = nil
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal("Gen. 'One'", assigns(:observation).reload.name.text_name)

    params[:naming][:name] = "'One' sp."
    params[:approved_name] = nil
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal("Gen. 'One'", assigns(:observation).reload.name.text_name)

    # Can we create species under the quoted genus?
    params[:naming][:name] = "'One' foo"
    params[:approved_name] = "'One' foo"
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal("Gen. 'One' foo",
                 assigns(:observation).reload.name.text_name)

    params[:naming][:name] = "'One' 'bar'"
    params[:approved_name] = "'One' 'bar'"
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal("Gen. 'One' sp. 'bar'",
                 assigns(:observation).reload.name.text_name)

    params[:naming][:name] = "'One' Author"
    params[:approved_name] = "'One' Author"
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal("Gen. 'One'", assigns(:observation).reload.name.text_name)
    assert_equal("Gen. 'One' Author", assigns(:observation).name.search_name)

    params[:naming][:name] = "'One' sp Author"
    params[:approved_name] = nil
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal("Gen. 'One'", assigns(:observation).reload.name.text_name)
    assert_equal("Gen. 'One' Author", assigns(:observation).name.search_name)

    params[:naming][:name] = "'One' sp. Author"
    params[:approved_name] = nil
    post(:create, params: params)
    assert_redirected_to(/#{expected_page}/)
    assert_equal("Gen. 'One'", assigns(:observation).reload.name.text_name)
    assert_equal("Gen. 'One' Author", assigns(:observation).name.search_name)
  end

  def test_create_observation_strip_images
    login("rolf")

    setup_image_dirs
    fixture = "#{MO.root}/test/images/geotagged.jpg"
    fixture = Rack::Test::UploadedFile.new(fixture, "image/jpeg")

    old_img1 = images(:turned_over_image)
    old_img2 = images(:in_situ_image)
    assert_false(old_img1.gps_stripped)
    assert_false(old_img2.gps_stripped)
    assert_false(old_img1.transferred)
    assert_false(old_img2.transferred)

    orig_file = old_img1.full_filepath("orig")
    path = orig_file.sub(%r{/[^/]*$}, "")
    FileUtils.mkdir_p(path) unless File.directory?(path)
    FileUtils.cp(fixture, orig_file)

    post(
      :create,
      params: {
        observation: {
          when: Time.zone.now,
          place_name: "Burbank, California, USA",
          lat: "45.4545",
          lng: "-90.1234",
          alt: "456",
          specimen: "0",
          thumb_image_id: "0",
          gps_hidden: "1",
          image: {
            "0" => {
              image: fixture,
              copyright_holder: "me",
              when: Time.zone.now
            }
          },
          good_image_ids: "#{old_img1.id} #{old_img2.id}"
        }
      }
    )

    obs = Observation.last
    assert_equal(3, obs.images.length)
    new_img = (obs.images - [old_img1, old_img2]).first
    # Unlike the update action, #create calls strip_images! (the
    # already-correct, verified #strip_gps! path) AFTER attach_good_images,
    # so it covers the brand-new image too -- and since its file genuinely
    # exists on disk (copied into place above), the strip genuinely
    # succeeds here. This is independent of Image::Processor#process,
    # which stays disabled in test either way.
    assert_true(new_img.gps_stripped)

    # Make sure it stripped the image which had already been created.
    assert_true(old_img1.reload.gps_stripped)
    assert_not_equal(File.size(fixture),
                     File.size(old_img1.full_filepath("orig")))

    # Second pre-existing image has missing file, so stripping should fail.
    assert_false(old_img2.reload.gps_stripped)
  end

  # -----------------------------------
  #  Test extended observation forms.
  # -----------------------------------

  def test_javascripty_name_reasons
    login("rolf")

    # If javascript isn't enabled, then checkbox isn't required.
    post(:create,
         params: {
           observation: { place_name: "Where, Japan", when: Time.zone.now },
           naming: {
             name: names(:coprinus_comatus).text_name,
             vote: { value: 3 },
             reasons: {
               "1" => { check: "0", notes: "" },
               "2" => { check: "0", notes: "foo" },
               "3" => { check: "1", notes: ""    },
               "4" => { check: "1", notes: "bar" }
             }
           }
         })
    assert_response(:redirect) # redirected = successfully created
    naming = Naming.find(assigns(:naming).id)
    reasons = naming.reasons_array.select(&:used?).map(&:num).sort
    assert_equal([2, 3, 4], reasons)

    # If javascript IS enabled, then checkbox IS required.
    post(:create,
         params: {
           observation: { place_name: "Where, Japan", when: Time.zone.now },
           naming: {
             name: names(:coprinus_comatus).text_name,
             vote: { value: 3 },
             reasons: {
               "1" => { check: "0", notes: "" },
               "2" => { check: "0", notes: "foo" },
               "3" => { check: "1", notes: ""    },
               "4" => { check: "1", notes: "bar" }
             }
           },
           was_js_on: "yes"
         })
    assert_response(:redirect) # redirected = successfully created
    naming = Naming.find(assigns(:naming).id)
    reasons = naming.reasons_array.select(&:used?).map(&:num).sort
    assert_equal([3, 4], reasons)
  end

  def test_create_with_image_upload
    login("rolf")

    time0 = Time.utc(2000)
    time1 = Time.utc(2001)
    time2 = Time.utc(2002)
    time3 = Time.utc(2003)
    week_ago = 1.week.ago

    setup_image_dirs
    file = Rails.root.join("test/images/Coprinus_comatus.jpg")
    file1 = Rack::Test::UploadedFile.new(file, "image/jpeg")
    file2 = Rack::Test::UploadedFile.new(file, "image/jpeg")
    file3 = Rack::Test::UploadedFile.new(file, "image/jpeg")

    new_image1 = Image.create(
      copyright_holder: "holder_1",
      when: time1,
      notes: "notes_1",
      user_id: users(:rolf).id,
      image: file1,
      content_type: "image/jpeg",
      created_at: week_ago
    )

    new_image2 = Image.create(
      copyright_holder: "holder_2",
      when: time2,
      notes: "notes_2",
      user_id: users(:rolf).id,
      image: file2,
      content_type: "image/jpeg",
      created_at: week_ago
    )

    # assert(new_image1.updated_at < 1.day.ago)
    # assert(new_image2.updated_at < 1.day.ago)
    File.stub(:rename, false) do
      post(
        :create,
        params: {
          observation: {
            place_name: "Zzyzx, Japan",
            when: time0,
            thumb_image_id: 0, # (make new image the thumbnail)
            notes: { Observation.other_notes_key => "blah" },
            image: {
              "0" => {
                image: file3,
                copyright_holder: "holder_3",
                when: time3,
                notes: "notes_3"
              }
            },
            good_image: {
              new_image1.id.to_s => {},
              new_image2.id.to_s => {
                notes: "notes_2_new"
              }
            },
            # (attach these two images once observation created)
            good_image_ids: "#{new_image1.id} #{new_image2.id}"
          }
        }
      )
    end
    assert_response(:redirect) # redirected = successfully created

    obs = Observation.find_by(where: "Zzyzx, Japan")
    assert_equal(rolf.id, obs.user_id)
    assert_equal(time0, obs.when)
    assert_equal("Zzyzx, Japan", obs.place_name)

    new_image1.reload
    new_image2.reload
    imgs = obs.images.sort_by(&:id)
    img_ids = imgs.map(&:id)
    assert_equal([new_image1.id, new_image2.id, new_image2.id + 1], img_ids)
    assert_equal(new_image2.id + 1, obs.thumb_image_id)
    assert_equal("holder_1", imgs[0].copyright_holder)
    assert_equal("holder_2", imgs[1].copyright_holder)
    assert_equal("holder_3", imgs[2].copyright_holder)
    assert_equal(time1, imgs[0].when)
    assert_equal(time2, imgs[1].when)
    assert_equal(time3, imgs[2].when)
    assert_equal("notes_1",     imgs[0].notes)
    assert_equal("notes_2_new", imgs[1].notes)
    assert_equal("notes_3",     imgs[2].notes)
    # assert(imgs[0].updated_at < 1.day.ago) # notes not changed
    # assert(imgs[1].updated_at > 1.day.ago) # notes changed
  end

  def test_image_upload_when_create_fails
    login("rolf")

    setup_image_dirs
    file = Rails.root.join("test/images/Coprinus_comatus.jpg")
    file = Rack::Test::UploadedFile.new(file, "image/jpeg")
    File.stub(:rename, false) do
      post(
        :create,
        params: {
          observation: {
            place_name: "", # will cause failure
            when: Time.zone.now,
            image: { "0": { image: file,
                            copyright_holder: "zuul",
                            when: Time.zone.now } }
          }
        }
      )
      assert_unprocessable
    end
    # Make sure image was created, but that it is unattached, and that it has
    # been kept in the @good_images array for attachment later.
    img = Image.find_by(copyright_holder: "zuul")
    assert(img)
    assert_equal([], img.observations)
    assert_equal([img.id],
                 @controller.instance_variable_get(:@good_images).map(&:id))
  end

  def test_image_upload_when_process_image_fails
    setup_image_dirs
    file = Rails.root.join("test/images/Coprinus_comatus.jpg")
    file = Rack::Test::UploadedFile.new(file, "image/jpeg")
    image = Image.create(user: users(:rolf),
                         copyright_holder: "zuul",
                         when: Time.current,
                         notes: "stubbed in test")
    params = {
      observation: {
        place_name: "USA",
        when: Time.current,
        image: {
          "0" => {
            image: file,
            copyright_holder: "zuul",
            when: Time.current
          }
        }
      }
    }
    login("rolf")

    # Simulate process_image failure.
    Image.stub(:new, image) do
      image.stub(:process_image, false) do
        post(:create, params: params)
      end
    end

    img = Image.find_by(copyright_holder: "zuul")

    assert(img, "Failed to create image")
    assert_equal([], img.observations, "Image should be unattached")
    assert_includes(@controller.instance_variable_get(:@bad_images), img,
                    "Failed to include image in @bad_images")
    assert_empty(@controller.instance_variable_get(:@good_images),
                 "Incorrectly included image in @good_images")
  end

  # --------------------------------------------------------------------
  #  Test notes with template
  # --------------------------------------------------------------------

  # Prove that create_observation renders note fields with template keys first,
  # in the order listed in the template
  def test_new_observation_with_notes_template
    user = users(:notes_templater)
    login(user.login)
    get(:new)

    assert_page_has_correct_notes_areas(
      expect_areas: { Cap: "", Nearby_trees: "", odor: "", Other: "" }
    )
  end

  def test_notes_to_name
    login("katrina")
    name = names(:coprinus_comatus)
    get(:new, params: { notes: { Field_Slip_ID: name.text_name } })

    # Name should be pre-filled in the naming autocompleter
    assert_select(
      "input[name='observation[naming][name]'][value=?]", name.text_name
    )
  end

  def test_collector_to_observation
    login("katrina")
    get(:new, params: { collector: mary.textile_name })

    # Collector value prefills the collector field (its own column, #4211)
    assert_select("input[name='observation[collector]'][value=?]",
                  mary.textile_name)
  end

  # Prove that notes are saved with template keys first, in the order listed in
  # the template, then Other, but without blank fields
  def test_create_observation_with_notes_template
    user = users(:notes_templater)
    params = { observation: sample_obs_fields }
    # Use defined Location to avoid issues with reloading Observation
    params[:observation][:place_name] = locations(:albion).name
    params[:observation][:notes] = {
      Nearby_trees: "?",
      Observation.other_notes_key => "Some notes",
      odor: "",
      Cap: "red"
    }
    expected_notes = {
      Cap: "red",
      Nearby_trees: "?",
      Observation.other_notes_key => "Some notes"
    }
    o_size = Observation.count

    login(user.login)
    post(:create, params: params)

    assert_equal(o_size + 1, Observation.count)
    obs = Observation.last.reload
    assert_redirected_to(action: :show, id: obs.id)
    assert_equal(expected_notes, obs.notes)
  end

  # --- Field Slip "Add Images or Other Data" workflow ---

  def test_new_from_field_slip_no_false_name_warning
    login("rolf")
    name = names(:agaricus_campestris)
    get(:new, params: {
          field_code: "TEST-001",
          notes: { Field_Slip_ID: "_#{name.text_name}_" }
        })
    assert_response(:success)

    # Name should be pre-filled into the naming name input
    assert_select("input[value=?]", name.text_name, { minimum: 1 },
                  "Name should be pre-filled into the form")

    # Should NOT show any name_messages warning/error alert
    assert_select("#name_messages", count: 0)
  end

  def test_new_from_field_slip_no_warning_without_name
    login("rolf")
    get(:new, params: { field_code: "TEST-001" })
    assert_response(:success)

    assert_select("#name_messages", count: 0)
  end

  # Specimen Available follows what this user did last, not whether a
  # field code is present. A code meant a specimen for some users and not
  # others; what the same user did last predicts it better. See #4932.
  def test_specimen_default_follows_the_users_last_observation
    login("rolf")
    last = Observation.recent_by_user(rolf).last
    assert_not_nil(last, "fixture: rolf needs a prior observation")

    last.update!(specimen: true)
    get(:new, params: { field_code: "TEST-001" })
    assert_specimen_checked(1, "should follow a specimen-bearing last obs")
    get(:new)
    assert_specimen_checked(1, "and does so without a field code too")

    last.update!(specimen: false)
    get(:new, params: { field_code: "TEST-001" })
    assert_specimen_checked(0, "a code alone must not check it")
  end

  def assert_specimen_checked(count, message)
    assert_response(:success)
    assert_select("input[type='checkbox'][name='observation[specimen]']" \
                  "[checked]", count: count, message: message)
  end

  # Stub-based regression coverage for the
  # `validate_observation` / `validate_naming` / `validate_vote`
  # failure branches (`@any_errors = true; false`). Observation,
  # Naming, and Vote have no `validates` clauses, so the only way
  # to reach those branches is by forcing `valid?` to return false
  # on the in-controller instance. We intercept `.new` to swap in
  # a pre-stubbed instance.
  def test_create_observation_fails_validation
    login("rolf")
    stub_valid_false_on(Observation) do
      post(:create, params: create_params_with_name)
    end
    assert_unprocessable
  end

  # `Observation#valid?` passes but `#save` itself fails - exercises
  # try_to_save_new_observation's own false-path, distinct from the
  # `valid?`-fails case above which never reaches that method's save call.
  def test_create_observation_save_fails
    login("rolf")
    stub_save_false_on(Observation) do
      post(:create, params: create_params_with_name)
    end
    assert_unprocessable
  end

  # Regression: a request sending `project_ids` without the `[]` array
  # suffix (a scalar String, not the checkbox-group Array shape) used
  # to crash `init_project_vars_for_reload`'s unguarded `.compact_blank`
  # on the failure-reload path. Copilot flagged the underlying
  # TO_ID_ARRAY gap on PR #5051 as a "suppressed" finding.
  def test_create_observation_fails_validation_with_malformed_project_ids
    login("rolf")
    params = create_params_with_name
    params[:observation] = params[:observation].merge(project_ids: "5")
    stub_valid_false_on(Observation) do
      post(:create, params: params)
    end
    assert_unprocessable
  end

  # Regression: a request sending a bare scalar for the whole
  # `observation` param instead of the expected nested hash used to
  # crash `create_observation_object`'s `.permit` call with
  # NoMethodError. Copilot flagged this on PR #5051 as a "suppressed"
  # finding on the sibling collection_number_params/
  # herbarium_record_params methods; this is the same shape one level
  # up.
  def test_create_observation_with_malformed_observation_param
    login("rolf")
    post(:create, params: { observation: "abc" })

    assert_unprocessable
  end

  # Regression: sending a bare scalar for collection_number/
  # herbarium_record instead of the expected nested hash used to
  # crash `.permit` (only defined on ActionController::Parameters,
  # not String). Copilot's actual finding on PR #5051.
  def test_create_observation_with_malformed_specimen_params
    login("rolf")
    params = create_params_with_name
    params[:observation] = params[:observation].merge(
      collection_number: "abc", herbarium_record: "xyz"
    )

    assert_difference("Observation.count", 1) do
      post(:create, params: params)
    end
    assert_not_equal(500, @response.status,
                     "Malformed specimen params should not 500")
  end

  def test_create_observation_fails_naming_validation
    login("rolf")
    stub_valid_false_on(Naming) do
      post(:create, params: create_params_with_name)
    end
    assert_unprocessable
  end

  def test_create_observation_fails_vote_validation
    login("rolf")
    stub_valid_false_on(Vote) do
      post(:create, params: create_params_with_name)
    end
    assert_unprocessable
  end

  # `update_good_images` flash-object-errors branch — when editing
  # an already-uploaded image's attributes (via `good_image[<id>]`)
  # and the save fails. Stub the loaded image's `save` to false.
  def test_create_with_good_image_save_fails
    login("rolf")
    img = images(:in_situ_image)
    img.define_singleton_method(:save) { |*| false }

    params = create_params_with_name.merge(
      observation: create_params_with_name[:observation].merge(
        good_image_ids: img.id.to_s,
        good_image: { img.id.to_s => { notes: "Forced change" } }
      )
    )
    Image.stub(:safe_find, img) do
      post(:create, params: params)
    end
    # Goal here is purely to exercise the `flash_object_errors`
    # branch — the create may or may not redirect, depending on
    # other state. Just confirm the image didn't actually persist
    # its forced change.
    assert_not_equal("Forced change", img.reload.notes)
  end

  # `validate_field_slip` rejects both of these before the save, so the
  # post-save branches only fire when the slip changed underneath us
  # between validation and application. A real race can't be staged, so
  # the status is stubbed — the point is that the branch reports rather
  # than failing silently.
  def test_create_warns_when_field_slip_turns_invalid_after_validation
    login("rolf")
    stub_update_field_slip(:invalid) do
      post(:create, params: create_params_with_name)
    end

    assert_flash_warning
  end

  def test_create_warns_when_field_slip_fills_after_validation
    login("rolf")
    stub_update_field_slip(:too_many) do
      post(:create, params: create_params_with_name)
    end

    assert_flash_warning
  end

  # The soft constraint: a checked project with a DIFFERENT field slip
  # prefix than the observation's slip is usually the form's remembered
  # leftover from the last event (2026 CMS fair postmortem: NEMF test
  # observations quietly joined the SMHF project). Warns everyone; the
  # ignore-warnings resubmit proceeds, since the deliberate case is
  # real.
  def test_create_warns_when_a_checked_project_has_a_different_prefix
    project = projects(:eol_project)
    login("rolf")

    assert_equal("EOL", project.field_slip_prefix, "premise")

    params = create_params_with_name.merge(field_code: "OPEN-0903")
    params[:observation] =
      params[:observation].merge(project_ids: [project.id.to_s])
    post(:create, params: params)

    assert_flash_warning
    assert_nil(FieldSlip.find_by(code: "OPEN-0903"),
               "nothing created; the form reloaded for confirmation")
    assert_select("#project_messages li", text: /#{project.title}/)

    params[:observation][:ignore_proj_conflicts] = "1"
    post(:create, params: params)

    obs = FieldSlip.find_by(code: "OPEN-0903")&.observation

    assert_not_nil(obs, "the confirmed resubmit goes through")
    assert_includes(project.observations.reload, obs)
  end

  def test_create_does_not_warn_when_the_prefixes_match
    project = projects(:open_membership_project)
    project.join(rolf)
    login("rolf")

    params = create_params_with_name.merge(field_code: "OPEN-0904")
    params[:observation] =
      params[:observation].merge(project_ids: [project.id.to_s])
    post(:create, params: params)

    obs = FieldSlip.find_by(code: "OPEN-0904")&.observation

    assert_not_nil(obs, "same-event project raises no warning")
    assert_includes(project.observations.reload, obs)
  end

  # The slip's own project is a target even though a typed code checks
  # no box: a violation surfaces BEFORE the save, in the same alert as
  # every other project problem, so the whole mess is fixable in one
  # pass (2026 CMS fair postmortem: the violation used to appear only
  # after Create).
  def test_create_surfaces_a_slip_project_violation_before_saving
    project = projects(:open_membership_project)
    project.update!(location: locations(:albion))
    login("rolf")

    # place_name is Massachusetts; the constraint is California.
    params = create_params_with_name.merge(field_code: "OPEN-0902")
    post(:create, params: params)

    assert_nil(FieldSlip.find_by(code: "OPEN-0902"),
               "nothing saved; the form reloaded with the warning")
    assert_flash_warning
    assert_select("#project_messages li", text: /#{project.title}/)

    # A non-admin's confirmed resubmit saves, but can't force the
    # project: the slip attaches and goes spare with its observation.
    params[:observation] = params[:observation].
                           merge(ignore_proj_conflicts: "1")
    post(:create, params: params)

    slip = FieldSlip.find_by(code: "OPEN-0902")
    obs = slip&.observation

    assert_not_nil(obs, "the slip still attaches")
    assert_not_includes(project.observations.reload, obs,
                        "the observation stays out of the project")
    assert_nil(slip.reload.project,
               "the slip goes spare along with its observation")
    assert_flash_warning
  end

  # Using another event's slip on purpose: "Use as Spare Slip" attaches
  # the slip with no project at all, ending the warning loop that
  # otherwise has no exit (an admin's Ignore would force the project
  # in, the opposite of spare use). The alert has to be VISIBLE too:
  # it lives inside the Projects panel, which used to collapse when
  # nothing was checked -- exactly the spare-use state.
  def test_create_use_spare_slip_attaches_without_any_project
    project = projects(:open_membership_project)
    project.update!(location: locations(:albion))
    login("rolf")

    params = create_params_with_name.merge(field_code: "OPEN-0906")
    post(:create, params: params)

    assert_flash_warning
    assert_select("#observation_projects_inner.collapse.#{EXPANDED}",
                  { count: 1 },
                  "the panel holding the explanation must be expanded")
    assert_select("input[name='observation[use_spare_slip]']" \
                  "[type='checkbox']")

    params[:observation] = params[:observation].merge(use_spare_slip: "1")
    post(:create, params: params)

    slip = FieldSlip.find_by(code: "OPEN-0906")
    obs = slip&.observation

    assert_not_nil(obs, "the spare resubmit saves")
    assert_nil(slip.reload.project, "the slip carries no project")
    assert_empty(obs.projects, "the observation joins nothing")
  end

  # Invariant 1 (#4932): an admin may force a violating observation
  # in. Ignore-and-resubmit is that deliberate act, so the observation
  # AND its slip land in the project together.
  def test_create_admin_ignore_forces_obs_and_slip_into_the_project
    project = projects(:open_membership_project)
    project.update!(location: locations(:albion))
    project.join(rolf)
    project.admin_group.users << rolf unless project.is_admin?(rolf)
    login("rolf")

    params = create_params_with_name.merge(field_code: "OPEN-0905")
    params[:observation] = params[:observation].
                           merge(ignore_proj_conflicts: "1")
    post(:create, params: params)

    slip = FieldSlip.find_by(code: "OPEN-0905")
    obs = slip&.observation

    assert_not_nil(obs)
    assert_includes(project.observations.reload, obs,
                    "the admin's ignore forces the add")
    assert_equal(project, slip.reload.project,
                 "the slip keeps its project alongside its observation")
  end

  # --------------------------------------------------------------------
  #  Landing on the slip review straight from Create (#5024)
  # --------------------------------------------------------------------

  # A reviewer whose new photo is a slip lands on the review page,
  # which waits out the QR jobs and the background read.
  def test_create_redirects_a_slip_reviewer_to_the_review_page
    image = images(:in_situ_image)
    make_slip_project_admin(rolf)
    login("rolf")

    with_decoded_slip_code("OPEN-0219") do
      post(:create, params: slip_photo_params(image))
    end

    assert_redirected_to(
      edit_image_field_slip_extract_path(image.id, await: 1)
    )
  end

  # A slip attached during this create (typed or scanned code -- the
  # QR jobs skip linked observations) gets its read started here.
  def test_create_with_matching_field_code_starts_the_read
    image = images(:in_situ_image)
    make_slip_project_admin(rolf)
    login("rolf")

    with_decoded_slip_code("OPEN-0777") do
      post(:create,
           params: slip_photo_params(image).merge(field_code: "OPEN-0777"))
    end

    assert_redirected_to(
      edit_image_field_slip_extract_path(image.id, await: 1)
    )
    assert(FieldSlipExtract.find_by(image_id: image.id).pending?,
           "the read starts here; the QR jobs skip linked observations")
  end

  # The QR jobs refuse an in-use slip, so the review page would sit on
  # its scan button with nothing running -- the redirect explains why,
  # naming the observation that has the slip.
  # Production race (obs 664468 warned about itself): the QR job can
  # attach the slip to THIS observation between the image upload and
  # the create request's own decode -- an in-memory association check
  # then reads stale nil while the slip's occurrence is fresh. The
  # decode stub performs the attach mid-request, exactly as the job
  # does when it wins the race.
  def test_create_no_in_use_warning_when_the_job_attached_to_this_obs
    image = images(:in_situ_image)
    make_slip_project_admin(rolf)
    login("rolf")

    attach_during_decode = lambda do |img|
      obs = img.observations.order(:id).last
      if obs&.occurrence_id.nil?
        FieldSlip::Attacher.attach(observation: obs, code: "OPEN-0910",
                                   user: rolf)
      end
      "OPEN-0910"
    end
    FieldSlip::QRDecoder.stub(:available?, true) do
      decode = ->(img) { qr_reading(attach_during_decode.call(img)) }
      FieldSlip::QRDecoder.stub(:reading, decode) do
        post(:create, params: slip_photo_params(image))
      end
    end

    assert_redirected_to(
      edit_image_field_slip_extract_path(image.id, await: 1)
    )
    obs = assigns(:observation)

    assert_equal("OPEN-0910", obs.reload.field_slip.code,
                 "premise: the slip is attached to this observation")
    assert_flash(
      [[:runtime_observation_success, { id: obs.id }]],
      on_fail: "a slip attached to this very observation is not in use"
    )
  end

  def test_create_explains_a_detected_code_already_in_use
    image = images(:in_situ_image)
    other = observations(:coprinus_comatus_obs)
    other.update!(occurrence: nil)
    slip = FieldSlip.find_or_create_by_code("OPEN-0880", other.user)
    other.field_slip = slip
    other.save!
    make_slip_project_admin(rolf)
    login("rolf")

    with_decoded_slip_code("OPEN-0880") do
      post(:create, params: slip_photo_params(image))
    end

    assert_redirected_to(
      edit_image_field_slip_extract_path(image.id, await: 1)
    )
    # The warning names the in-use code and links the observation that
    # holds the slip -- that explanation IS the behavior under test.
    assert_flash(
      [[:runtime_observation_success, { id: assigns(:observation).id }],
       [:observation_field_slip_in_use,
        { code: "OPEN-0880",
          url: permanent_observation_path(other.id) }]]
    )
  end

  # A photographed code for some OTHER slip than the attached one is
  # never auto-reviewed into this observation.
  def test_create_ignores_a_code_that_mismatches_the_attached_slip
    image = images(:in_situ_image)
    make_slip_project_admin(rolf)
    login("rolf")

    with_decoded_slip_code("OPEN-0219") do
      post(:create,
           params: slip_photo_params(image).merge(field_code: "OPEN-0777"))
    end

    assert_response(:redirect)
    assert_no_match(/field_slip_extract/, @response.location.to_s)
    assert_nil(FieldSlipExtract.find_by(image_id: image.id))
  end

  # Most observations in a slip-prefix project eventually carry a
  # slip, so a scan that found no code warns -- with a link to the
  # scan page -- instead of staying silent (zbar missed ~27% of slip
  # photos at the 2026 CMS fair).
  def test_create_warns_when_no_slip_was_detected
    image = images(:in_situ_image)
    project = projects(:open_membership_project)
    project.join(rolf)
    make_slip_project_admin(rolf)
    login("rolf")

    params = slip_photo_params(image)
    params[:observation] =
      params[:observation].merge(project_ids: [project.id.to_s])
    with_decoded_slip_code(nil) do
      post(:create, params: params)
    end

    assert_response(:redirect)
    scan_path = field_slip_scan_observation_path(assigns(:observation).id)
    assert_includes(get_last_flash.to_s, scan_path)
    assert_flash_warning
  end

  # Two slips in one photo: the QR names no single slip, and the model
  # read is still running, so there is nothing to warn about yet.
  def test_create_does_not_warn_while_a_two_slip_photo_is_read
    image = images(:in_situ_image)
    project = projects(:open_membership_project)
    project.join(rolf)
    make_slip_project_admin(rolf)
    login("rolf")

    params = slip_photo_params(image)
    params[:observation] =
      params[:observation].merge(project_ids: [project.id.to_s])
    with_decoded_slip_code(nil, qr_present: true) do
      post(:create, params: params)
    end

    assert_response(:redirect)
    scan_path = field_slip_scan_observation_path(assigns(:observation).id)
    assert_not_includes(get_last_flash.to_s, scan_path)
  end

  def test_create_does_not_warn_outside_prefix_projects
    image = images(:in_situ_image)
    make_slip_project_admin(rolf)
    login("rolf")

    with_decoded_slip_code(nil) do
      post(:create, params: slip_photo_params(image))
    end

    assert_response(:redirect)
    # "does not warn" here means no field-slip-prefix warning -- the
    # place_name in slip_photo_params ("Right Here, Massachusetts,
    # USA") doesn't match a fixture Location, so the redirect to
    # new_location_path also flashes runtime_location_not_found
    # alongside the ordinary create-success message.
    new_obs = assigns(:observation)
    assert_not_nil(new_obs, "Cannot find new Observation")
    assert_flash_warning(
      [[:runtime_observation_success, { id: new_obs.id }],
       [:runtime_location_not_found,
        { name: "Right Here, Massachusetts, USA" }]]
    )
  end

  # Ordinary uploads never pay for the scan or get detoured: the gate
  # is admin-ship of a project with a field-slip prefix.
  def test_create_does_not_detour_ordinary_uploads
    login("katrina")

    assert_not(
      Project.where.not(field_slip_prefix: nil).
        exists?(admin_group_id: katrina.user_group_ids),
      "premise: katrina reviews no slip projects"
    )

    with_decoded_slip_code("OPEN-0219") do
      post(:create,
           params: modified_generic_params({ naming: { vote: {} } }, katrina))
    end

    assert_response(:redirect)
    assert_no_match(/field_slip_extract/, @response.location.to_s)
  end

  # Android's system photo picker offers no camera (iOS builds one into
  # its picker), so the form carries a dedicated capture input that
  # opens the camera directly. Single-shot by nature: no `multiple`.
  def test_new_offers_a_direct_camera_capture_input
    login("rolf")
    get(:new)

    assert_select(
      "input[type='file'][capture='environment'][accept='image/*']"
    )
    assert_select(
      "input[type='file'][capture='environment'][multiple]", false,
      "a capture input returns one photo per tap"
    )
  end

  # The upload row says what the form already does (whole-form drop
  # target, document-level paste) and names the picker honestly --
  # "Select Photos" opens the photo library on mobile, the file
  # browser on desktop. The hint is CSS-hidden on touch devices.
  def test_new_upload_row_offers_drop_hint_and_photo_buttons
    login("rolf")
    get(:new)

    assert_select("span.drop-paste-hint", text: :drop_or_paste_images.l)
    assert_select("span.file-field", text: /#{:select_photos.l}/)
    assert_select("span.file-field", text: /#{:take_photo.l}/)
    # The button text isn't a <label> for the inputs, so each needs
    # its own accessible name.
    assert_select("input[type='file'][aria-label=?]", :select_photos.l)
    assert_select("input[type='file'][aria-label=?]", :take_photo.l)
  end

  # Reported at the 2026 SMHF event: confirming a flagged free-text
  # locality looped forever. The validator gate (dubious_reasons_for
  # approved:) was fine -- the RE-RENDERED form never embedded
  # approved_where, because nothing assigned @place_name on the
  # dubious reload, so the resubmit never carried the approval.
  def test_create_dubious_place_rerender_embeds_approved_where
    login("rolf")
    where = "Sunshine Foray/ Dunton Medows"

    params = create_params_with_name
    params[:observation] = params[:observation].merge(place_name: where)
    post(:create, params: params)

    assert_select("form#observation_form[action*=?]", "approved_where",
                  true, "the reloaded form must carry the approval")

    params[:approved_where] = where
    post(:create, params: params)

    obs = assigns(:observation)

    assert_predicate(obs, :persisted?,
                     "the approved resubmit must go through")
    assert_equal(where, obs.where)
  end

  # The other half of the sticky-garbage report: an EXISTING slip code
  # never got current_user set, which nil-guarded away the location
  # cascade's user-dependent steps -- so after one free-text
  # observation, the form kept defaulting to that free text instead of
  # the user's last real location.
  def test_new_with_existing_slip_code_prefers_last_located_observation
    located = rolf.observations.where.not(location_id: nil).
              order(created_at: :desc, id: :desc).first

    assert_not_nil(located, "premise: rolf has a located observation")

    Observation.create!(user: rolf, when: Time.zone.today,
                        where: "Sunshine Foray/ Dunton Medows")
    slip = FieldSlip.find_or_create_by_code("OPEN-0930", rolf)
    slip.update_columns(project_id: nil)

    login("rolf")
    get(:new, params: { field_code: "OPEN-0930" })

    assert_equal(located.location, assigns(:observation).location,
                 "the cascade's last-located step must win over " \
                 "the previous observation's free text")
  end

  # The reported path had NO field code: a plain new-observation form
  # (slip arrives as a photo later) defaulted Locality from the
  # previous observation even when that was dubious free text -- so
  # one unrecognized slip location re-prompted the confirmation on
  # every following create. A dubious free-text locality is never
  # carried forward; the last located observation is used instead.
  def test_new_locality_default_skips_dubious_free_text
    located = rolf.observations.where.not(location_id: nil).
              order(created_at: :desc, id: :desc).first

    assert_not_nil(located, "premise: rolf has a located observation")

    Observation.create!(user: rolf, when: Time.zone.today,
                        where: "Sunshine Foray/ Dunton Medows")

    login("rolf")
    get(:new)

    assert_equal(located.location, assigns(:observation).location)
  end

  # Clean free text (a well-formed name MO just does not know) is a
  # legitimate repeated locality and still carries forward.
  def test_new_locality_default_keeps_clean_free_text
    where = "Somewhere Nice, Massachusetts, USA"

    assert_not(Location.dubious_name?(where, false, false),
               "premise: the name is clean, just unknown")

    Observation.create!(user: rolf, when: Time.zone.today, where: where)

    login("rolf")
    get(:new)

    assert_equal(where, assigns(:observation).where)
  end

  private

  def make_slip_project_admin(user)
    project = projects(:open_membership_project)
    project.admin_group.users << user unless project.is_admin?(user)
  end

  def slip_photo_params(image)
    modified_generic_params(
      { observation: { good_image_ids: image.id.to_s },
        naming: { vote: {} } }, rolf
    )
  end

  def with_decoded_slip_code(code, qr_present: !code.nil?, &block)
    FieldSlip::QRDecoder.stub(:available?, true) do
      FieldSlip::QRDecoder.stub(:reading, qr_reading(code, qr_present:),
                                &block)
    end
  end

  def qr_reading(code, qr_present: !code.nil?)
    FieldSlip::QRDecoder::Reading.new(slip_code: code, qr_present:)
  end

  def stub_update_field_slip(status)
    @controller.define_singleton_method(:update_field_slip) { |*| status }
    yield
  ensure
    @controller.singleton_class.remove_method(:update_field_slip)
  end

  def create_params_with_name
    {
      observation: {
        when: Time.zone.now,
        place_name: "Somewhere, Massachusetts, USA",
        specimen: "0",
        thumb_image_id: "0"
      },
      naming: { name: "Agaricus campestris", vote: { value: "3" } }
    }
  end

  # Stub `klass.new(*args)` so every instance built inside the
  # controller has `valid?` returning false. MiniTest's `stub` can't
  # do "any_instance" — we intercept the constructor and stub the
  # one instance after it's built.
  def stub_valid_false_on(klass, &block)
    stub_new_with(klass, :valid?, false, &block)
  end

  def stub_save_false_on(klass, &block)
    stub_new_with(klass, :save, false, &block)
  end

  def stub_new_with(klass, method_name, return_value)
    original_new = klass.method(:new)
    klass.define_singleton_method(:new) do |*args, **kwargs|
      obj = original_new.call(*args, **kwargs)
      obj.define_singleton_method(method_name) { |*| return_value }
      obj
    end
    yield
  ensure
    klass.singleton_class.remove_method(:new)
  end
end
