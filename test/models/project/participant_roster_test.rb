# frozen_string_literal: true

require("test_helper")

class Project::ParticipantRosterTest < UnitTestCase
  def setup
    super
    @project = projects(:falmouth_2023_09_project)
    @obs = @project.observations.order(:id).to_a
    @andrew = participants(:karwowski_participant)
  end

  def test_rows_include_project_people_and_linked_participants
    Observation::ParticipantSync.new(@obs.first).assign!([@andrew])
    rows = roster.rows

    andrew_row = rows.find { |row| row.participant == @andrew }
    assert_equal(1, andrew_row.collected)
    assert_equal("akarwowski", andrew_row.inat_handle)
    admin_row = rows.find { |row| row.account == dick }
    assert_not_nil(admin_row, "Admins belong on the roster")
    assert_equal(0, admin_row.collected)
    assert_equal(rows.map { |row| row.name.downcase }.sort,
                 rows.map { |row| row.name.downcase })
  end

  def test_alias_users_join_the_roster
    ProjectAlias.create!(project: @project, name: "KBD", target: katrina)

    assert_equal(katrina, roster.alias_users["kbd"])
    assert(roster.rows.any? { |row| row.account == katrina })
  end

  def test_unresolved_counts_unlinked_collector_text
    set_collector(@obs[0], "A Karwowski")
    set_collector(@obs[1], "A Karwowski")
    set_collector(@obs[2], "Somebody Else")

    assert_equal(2, roster.unresolved["A Karwowski"])
    assert_equal(1, roster.unresolved["Somebody Else"])
  end

  def test_suggestions_by_reason
    Observation::ParticipantSync.new(@obs[3]).assign!([@andrew])
    ProjectAlias.create!(project: @project, name: "DM", target: dick)
    set_collector(@obs[0], "Andy Karwowsky")
    set_collector(@obs[1], "DM")
    set_collector(@obs[2], "Unrelated Person")

    groups = suggestions
    assert_equal(:similar, group_for(groups, "Andy Karwowsky").reason)
    assert_equal(@andrew, group_for(groups, "Andy Karwowsky").candidate.
                          participant)
    assert_equal(:alias, group_for(groups, "DM").reason)
    assert_nil(group_for(groups, "Unrelated Person").candidate)
  end

  def test_suggestions_by_inat_handle_and_same_name
    Observation::ParticipantSync.new(@obs[3]).assign!([@andrew])
    set_collector(@obs[0], "Andrew K. Karwowski (akarwowski)")
    assert_equal(:inat, group_for(suggestions,
                                  "Andrew K. Karwowski (akarwowski)").reason)

    set_collector(@obs[0], "Andrew J. Karwowski")
    assert_equal(:name, group_for(suggestions, "Andrew J. Karwowski").reason)
  end

  def test_marked_pairs_are_not_suggested
    Observation::ParticipantSync.new(@obs[3]).assign!([@andrew])
    set_collector(@obs[0], "Andy Karwowsky")
    ParticipantDistinction.mark!("Andy Karwowsky", "Andrew Karwowski")

    assert_nil(group_for(suggestions, "Andy Karwowsky").candidate)
  end

  def test_unmatched_strings_group_by_surname
    set_collector(@obs[0], "Beth Plischke")
    set_collector(@obs[1], "B. Plischke")
    set_collector(@obs[2], "Other Name")

    group = group_for(suggestions, "B. Plischke")
    assert_equal(["B. Plischke", "Beth Plischke"], group.texts.map(&:first))
    assert_equal("Beth Plischke", group.default_name)
    assert_equal(2, group.observation_count)

    ParticipantDistinction.mark!("Beth Plischke", "B. Plischke")
    assert_equal(["B. Plischke"],
                 group_for(suggestions, "B. Plischke").texts.map(&:first))
  end

  # Different first names keep two people apart; a string naming
  # several people comes last, alone.
  def test_strings_naming_other_people_stay_apart
    set_collector(@obs[0], "Beth Plischke")
    set_collector(@obs[1], "Anne Plischke")
    set_collector(@obs[2], "Beth and Anne Plischke")

    groups = suggestions
    assert_equal(["Beth Plischke"],
                 group_for(groups, "Beth Plischke").texts.map(&:first))
    several = groups.last
    assert(several.several_people?)
    assert_equal([["Beth and Anne Plischke", 1]], several.texts)
    assert_not(group_for(groups, "Beth Plischke").several_people?)
  end

  def test_names_in
    assert_equal(["Beth Karwowski", "Andrew Karwowski"],
                 Project::ParticipantSuggestions.names_in(
                   "Beth and Andrew Karwowski"
                 ))
    assert_equal(%w[Beth Andrew],
                 Project::ParticipantSuggestions.names_in("Beth & Andrew"))
    assert_equal(%w[Hidalgo Korejia],
                 Project::ParticipantSuggestions.names_in("Hidalgo / Korejia"))
    assert_equal(["w/ Catie Shiah"],
                 Project::ParticipantSuggestions.names_in("w/ Catie Shiah"))
  end

  def test_confirmation_attaches_and_rewrites_collector_text
    set_collector(@obs[0], "Andy Karwowsky")
    set_collector(@obs[1], "Andy Karwowsky")
    confirmation = Project::ParticipantConfirmation.new(@project)
    assert_equal(2, confirmation.preview(["Andy Karwowsky"]))

    confirmation.attach!(["Andy Karwowsky"], @andrew)

    assert_equal(2, confirmation.changed)
    assert_equal("Andrew Karwowski", @obs[0].reload.collector)
    assert_equal([@andrew], @obs[1].reload.participants.to_a)
    assert_equal(@andrew, Participant.matching("Andy Karwowsky"))
  end

  def test_confirmation_keeps_a_spelling_another_participant_holds
    set_collector(@obs[0], "A. Karwowski")
    other = Participant.create!(name: "Another Person")
    confirmation = Project::ParticipantConfirmation.new(@project)
    confirmation.attach!(["A. Karwowski"], other)

    assert_equal(["A. Karwowski"], confirmation.skipped)
    assert_equal(@andrew, Participant.matching("A. Karwowski"))
    assert_equal([other], @obs[0].reload.participants.to_a)
  end

  def test_confirmation_splits_a_string_naming_several_people
    set_collector(@obs[0], "Beth and Andrew Karwowski")
    beth = Project::ParticipantConfirmation.named("Beth Karwowski")
    andrew = Project::ParticipantConfirmation.named("Andrew Karwowski")
    assert_equal(@andrew, andrew)

    Project::ParticipantConfirmation.new(@project).
      split!("Beth and Andrew Karwowski", [beth, andrew])

    assert_equal([beth, andrew].sort_by(&:id),
                 @obs[0].reload.participants.sort_by(&:id))
    assert_equal("Beth Karwowski, Andrew Karwowski", @obs[0].collector)
  end

  def test_candidate_keys
    assert_equal(@andrew,
                 Project::ParticipantConfirmation.candidate("p#{@andrew.id}"))
    assert_equal(Participant.for_user(katrina),
                 Project::ParticipantConfirmation.candidate("u#{katrina.id}"))
    assert_nil(Project::ParticipantConfirmation.candidate("x1"))
    assert_nil(Project::ParticipantConfirmation.named(" "))
  end

  private

  def roster = Project::ParticipantRoster.new(@project)
  def suggestions = Project::ParticipantSuggestions.new(roster).groups

  def set_collector(obs, text)
    obs.update_columns(collector: text, collector_user_id: nil)
    ObservationParticipant.where(observation: obs).delete_all
  end

  def group_for(groups, text)
    groups.find { |group| group.texts.map(&:first).include?(text) }
  end
end
