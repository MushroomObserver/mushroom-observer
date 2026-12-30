# frozen_string_literal: true

require("test_helper")

class ParticipantsControllerTest < FunctionalTestCase
  include QueryParamRoundTripTestHelpers

  def test_create_query_from_url_params_recognizes_every_top_level_param
    login
    assert_all_top_level_params_survive(Query::Participants, :Participant)
  end

  def test_index_lists_visible_participants
    get(:index)

    assert_response(:success)
    assert_select("a[href='#{participant_path(andrew.id)}']")
    assert_select("a[href='#{participant_path(hidden.id)}']", count: 0)
    assert_select("a[href='#{participants_path(hidden: true)}']")
  end

  def test_index_hidden_lists_hidden_participants
    Participant.create!(name: "Another Mistake", hidden: true)
    get(:index, params: { hidden: true })

    assert_response(:success)
    assert_select("a[href='#{participant_path(hidden.id)}']")
    assert_select("a[href='#{participant_path(andrew.id)}']", count: 0)
    assert_select("a[href='#{participants_path}']")
  end

  # One match goes straight to its page.
  def test_index_pattern_matches_spellings
    get(:index, params: { pattern: "Karwowsk" })
    assert_redirected_to(participant_path(andrew.id))
  end

  def test_show_lists_identities_counts_and_log
    obs = observations(:minimal_unknown_obs)
    PaperTrail.request(whodunnit: mary.id.to_s) do
      obs.update!(collector: "A. Karwowski")
    end
    get(:show, params: { id: andrew.id })

    assert_response(:success)
    assert_select("#participant_spellings", text: /A\. Karwowski/)
    assert_select("#participant_details a[href*='inaturalist.org/people/" \
                  "akarwowski']")
    assert_select("#participant_observations a[href='" \
                  "#{observations_path(participant: andrew.id)}']",
                  text: :participant_role_collected_count.l(count: 1))
    assert_select("#participant_log td",
                  text: :participant_event_link_create.l)
  end

  def test_show_names_the_survivor_of_a_merge
    hidden.update!(merged_into: andrew)
    get(:show, params: { id: hidden.id })

    assert_select(".alert a[href='#{participant_path(andrew.id)}']")
  end

  def test_show_logs_what_a_merge_moved_and_undo_could_not
    obs = observations(:minimal_unknown_obs)
    dup = Participant.create!(name: "Andy K")
    obs.update!(collector: "Andy K")
    Participant::Merge.new(merged: dup, survivor: andrew, note: "Same").
      merge!
    obs.reload.update!(collector: "Someone Else Entirely")
    Participant::Unmerge.new(merged: dup.reload, note: "Undo").unmerge!
    get(:show, params: { id: dup.id })

    assert_select(".participant-log-moved",
                  text: :participant_log_moved.l(observations: 1,
                                                 spellings: 1))
    assert_select(".participant-log-conflicts a[href='" \
                  "#{permanent_observation_path(id: obs.id)}']")
  end

  def test_show_for_a_missing_participant
    get(:show, params: { id: 0 })
    assert_redirected_to(participants_path)
  end

  def test_new_requires_login
    get(:new)
    assert_redirected_to(new_account_login_path)
  end

  def test_new_and_edit_forms
    login
    get(:new)
    assert_select("form[action='#{participants_path}']")
    assert_select("input[name='participant[name]']")
    assert_select("textarea[name='participant[spellings]']")

    get(:edit, params: { id: andrew.id })
    assert_select("form[action='#{participant_path(andrew.id)}']")
    assert_select("textarea[name='participant[spellings]']",
                  text: /A\. Karwowski\s+Andrew Karwowsk/)
  end

  def test_edit_with_an_account_shows_its_inat_handle
    login
    get(:edit, params: { id: participants(:rolf_participant).id })

    assert_select("input[name='participant[inat_username]']", count: 0)
  end

  def test_create
    login("mary")
    post(:create, params: { participant: {
           name: "Svetlana McCoy-Rusanova", inat_username: "",
           user_login: "", spellings: "S McCoy-Rusanova\nSvetlana M-R"
         } })

    created = Participant.find_by(name: "Svetlana McCoy-Rusanova")
    assert_not_nil(created, "Cannot find the new Participant")
    assert_redirected_to(participant_path(created.id))
    assert_equal(["S McCoy-Rusanova", "Svetlana M-R"],
                 created.spellings.map(&:spelling))
    assert_nil(created.user_id)
    assert_equal(mary.id.to_s,
                 ParticipantVersion.where(participant: created).
                 first.whodunnit)
  end

  def test_create_with_an_unknown_login_redisplays
    login
    post(:create, params: { participant: { name: "Someone",
                                           user_login: "no_such_login" } })

    assert_unprocessable
    assert_flash_error
    assert_select("form[data-turbo='true']")
    assert_nil(Participant.find_by(name: "Someone"))
  end

  def test_update_links_an_account_and_replaces_spellings
    login
    patch(:update, params: { id: andrew.id, participant: {
            name: "Andrew Karwowski", user_login: "dick",
            spellings: "A. Karwowski\nA. Kurwowski"
          } })

    assert_redirected_to(participant_path(andrew.id))
    andrew.reload
    assert_users_equal(dick, andrew.user)
    assert_equal(["A. Karwowski", "A. Kurwowski"],
                 andrew.spellings.map(&:spelling))
  end

  def test_update_rejects_a_spelling_another_participant_has
    participants(:rolf_participant).add_spelling("R. Singer")
    login
    patch(:update, params: { id: andrew.id, participant: {
            name: "Andrew Karwowski", spellings: "R. Singer"
          } })

    assert_unprocessable
    assert_equal(["A. Karwowski", "Andrew Karwowsk"],
                 andrew.reload.spellings.map(&:spelling))
  end

  def test_update_without_a_name_redisplays
    login
    patch(:update, params: { id: andrew.id, participant: { name: " " } })

    assert_unprocessable
    assert_equal("Andrew Karwowski", andrew.reload.name)
  end

  def test_destroy_is_for_admins
    login
    delete(:destroy, params: { id: andrew.id })
    assert_redirected_to(participant_path(andrew.id))
    assert(Participant.exists?(andrew.id))

    make_admin
    delete(:destroy, params: { id: andrew.id })
    assert_redirected_to(participants_path)
    assert_not(Participant.exists?(andrew.id))
  end

  private

  def andrew = participants(:karwowski_participant)
  def hidden = participants(:hidden_participant)
end
