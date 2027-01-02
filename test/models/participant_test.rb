# frozen_string_literal: true

require("test_helper")

class ParticipantTest < UnitTestCase
  def test_for_user_creates_one_participant_per_account
    user = users(:mary)
    participant = Participant.for_user(user)

    assert_users_equal(user, participant.user)
    assert_equal(user.name, participant.name)
    assert_equal(participant, Participant.for_user(user))
  end

  def test_creating_does_not_link_the_creator
    participant = Participant.create!(name: "Svetlana McCoy-Rusanova")
    assert_nil(participant.user_id)
  end

  def test_matching_by_spelling_name_or_handle
    andrew = participants(:karwowski_participant)

    assert_equal(andrew, Participant.matching("a. karwowski"))
    assert_equal(andrew, Participant.matching(" Andrew  Karwowski "))
    assert_equal(andrew, Participant.matching("akarwowski"))
    assert_nil(Participant.matching("Nobody Known"))
    assert_nil(Participant.matching(""))
  end

  def test_a_new_participant_holds_its_account_spellings
    tricky = Participant.for_user(dick)

    assert_equal(["dick", "Tricky Dick", "Tricky Dick (dick)"],
                 tricky.spellings.map(&:spelling).sort_by(&:downcase))
    assert_empty(tricky.participant_versions.where(item_type:
                                                     "ParticipantSpelling"))
  end

  # The same letters, however iNat or a slip decorates them.
  def test_matching_by_letters
    tricky = Participant.for_user(dick)

    assert_equal(tricky, Participant.matching("@Tricky_Dick (iNat)"))
    assert_equal(tricky, Participant.matching("w/ tricky-dick"))
    assert_equal(tricky, Participant.matching("trickydick"))
    assert_nil(Participant.matching("T Dick"), "Too few letters to match")
    assert_nil(Participant.matching("trickydick680"),
               "A login with digits is not the name without them")
  end

  def test_matching_by_letters_skips_placeholders
    Participant.create!(name: "Unknown")
    assert_nil(Participant.matching("[unknown]"))
  end

  def test_matching_follows_a_merge
    andrew = participants(:karwowski_participant)
    hidden = participants(:hidden_participant)
    hidden.update!(merged_into: andrew)
    hidden.add_spelling("Andy K")

    assert_equal(andrew, Participant.matching("Andy K"))
  end

  def test_most_observed_picks_the_participant_with_more_links
    rolf = participants(:rolf_participant)
    andrew = participants(:karwowski_participant)
    link(observations(:coprinus_comatus_obs), andrew)
    link(observations(:minimal_unknown_obs), andrew)
    link(observations(:detailed_unknown_obs), rolf)

    assert_equal(andrew, Participant.most_observed([rolf, andrew]))
  end

  def test_inat_handle_and_collector_text
    rolf = participants(:rolf_participant)
    rolf.user.update!(inat_username: "rolfsinger")
    andrew = participants(:karwowski_participant)

    assert_equal("rolfsinger", rolf.reload.inat_handle)
    assert_equal(rolf.user.unique_text_name, rolf.collector_text)
    assert_equal("akarwowski", andrew.inat_handle)
    assert_equal("Andrew Karwowski", andrew.collector_text)
  end

  def test_inat_handle_cannot_belong_to_a_user_or_two_participants
    users(:mary).update!(inat_username: "maryinat")

    taken = Participant.new(name: "Someone", inat_username: "MaryInat")
    assert_not(taken.valid?)
    duplicate = Participant.new(name: "Other", inat_username: "akarwowski")
    assert_not(duplicate.valid?)
    linked = Participant.new(name: "Linked", user: users(:dick),
                             inat_username: "dickinat")
    assert_not(linked.valid?)
  end

  def test_a_spelling_belongs_to_one_participant
    andrew = participants(:karwowski_participant)
    andrew.add_spelling("A. KARWOWSKI")
    assert_equal(2, andrew.spellings.count, "Same spelling, other case")

    other = participants(:rolf_participant)
    spelling = other.spellings.build(spelling: "a. karwowski")
    assert_not(spelling.valid?)
  end

  def test_anyone_logged_in_can_edit
    participant = participants(:rolf_participant)
    assert(participant.can_edit?(users(:mary)))
    assert_not(participant.can_edit?(nil))
  end

  def test_change_log_records_edits_events_and_notes
    PaperTrail.request(whodunnit: mary.id.to_s) do
      participant = Participant.create!(name: "Svetlana M R")
      participant.update!(name: "Svetlana McCoy-Rusanova")
      participant.add_spelling("S McCoy-Rusanova")
      participant.hide!(note: "Entered twice")
      participant.unhide!(note: "Not a duplicate")

      log = ParticipantVersion.where(participant:).order(:id)
      assert_equal(%w[create update create hide unhide], log.map(&:event))
      assert_equal(["Svetlana M R", "Svetlana McCoy-Rusanova"],
                   log.second.changeset["name"])
      assert_equal("ParticipantSpelling", log.third.item_type)
      assert_equal(["Entered twice", "Not a duplicate"],
                   log.last(2).map(&:note))
      assert_users_equal(mary, log.first.user)
    end
  end

  def test_hide_and_unhide
    participant = participants(:rolf_participant)
    participant.hide!(note: "Test")
    assert(participant.reload.hidden)
    assert_not_includes(Participant.visible, participant)
    participant.unhide!(note: "Test")
    assert_includes(Participant.visible, participant.reload)
  end

  def test_pattern_searches_names_and_spellings
    andrew = participants(:karwowski_participant)
    assert_includes(Participant.pattern("Karwowsk"), andrew)
    assert_includes(Participant.pattern("A. Karw"), andrew)
    assert_not_includes(Participant.pattern("Karwowsk"),
                        participants(:rolf_participant))
  end

  private

  def link(obs, participant)
    ObservationParticipant.create!(observation: obs, participant:,
                                   role: :collected, source: :entered)
  end
end
