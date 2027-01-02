# frozen_string_literal: true

require("test_helper")

class Observation::IdentifierSyncTest < UnitTestCase
  def setup
    @obs = observations(:minimal_unknown_obs)
  end

  def test_a_user_link_identifies_their_participant
    id_by(rolf.textile_name)

    assert_equal([participants(:rolf_participant)], identified)
  end

  def test_a_spelling_identifies_that_participant
    id_by("A. Karwowski")

    assert_equal([participants(:karwowski_participant)], identified)
    assert_equal("entered", links.sole.source)
  end

  def test_a_change_replaces_the_link_and_a_blank_removes_it
    id_by("A. Karwowski")
    id_by(rolf.textile_name)
    assert_equal([participants(:rolf_participant)], identified)

    id_by("")
    assert_empty(identified)
  end

  def test_unknown_text_stays_text_outside_the_form
    id_by("Some Visiting Expert")

    assert_empty(identified)
  end

  def test_the_form_creates_a_participant_for_a_new_name
    @obs.form_creates_participants = true
    id_by("Some Visiting Expert")

    assert_equal(["Some Visiting Expert"], identified.map(&:name))
  end

  # The collector's link is a different role and stays put.
  def test_leaves_the_collected_link_alone
    Observation::ParticipantSync.new(@obs).
      assign!([participants(:karwowski_participant)])
    id_by(rolf.textile_name)

    assert_equal([participants(:karwowski_participant)],
                 ObservationParticipant.collected.where(observation: @obs).
                   map(&:participant))
  end

  private

  def id_by(text)
    @obs.update!(notes: @obs.notes.to_h.merge(Field_Slip_ID_By: text))
  end

  def links
    ObservationParticipant.identified.where(observation: @obs).to_a
  end

  def identified = links.map(&:participant)
end
