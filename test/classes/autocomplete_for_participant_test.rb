# frozen_string_literal: true

require("test_helper")

class AutocompleteForParticipantTest < UnitTestCase
  def test_matches_names_and_spellings
    andrew = participants(:karwowski_participant)
    names = matches("A").pluck(:name)

    assert_includes(names, andrew.name)
    assert_not_includes(names, participants(:hidden_participant).name)
    assert_includes(matches("K").pluck(:id), andrew.id)
  end

  def test_shows_the_account_form_of_a_linked_participant
    assert_includes(matches("R").pluck(:name), rolf.unique_text_name)
  end

  # Their text names the User; saving it creates the User's Participant.
  def test_includes_users_without_a_participant_with_no_id
    assert_nil(Participant.find_by(user: dick), "premise")
    match = matches(dick.login[0]).find do |m|
      m[:name] == dick.unique_text_name
    end

    assert_equal(0, match&.dig(:id))
  end

  def test_project_participants_come_first
    project = projects(:falmouth_2023_09_project)
    obs = project.observations.first
    zed = Participant.create!(name: "Zed Aardvark")
    Observation::ParticipantSync.new(obs).assign!([zed])

    first = Autocomplete::ForParticipant.new(string: "A",
                                             project_id: project.id).
            matching_records.second
    assert_equal(zed.id, first[:id])
  end

  def test_exact_match
    andrew = participants(:karwowski_participant)
    exact = Autocomplete::ForParticipant.new(string: "A. Karwowski").
            first_matching_record

    assert_equal([andrew.id], exact.pluck(:id))
    assert_empty(Autocomplete::ForParticipant.new(string: "Nobody").
                 first_matching_record)
  end

  private

  def matches(letter)
    Autocomplete::ForParticipant.new(string: letter).matching_records.drop(1)
  end
end
