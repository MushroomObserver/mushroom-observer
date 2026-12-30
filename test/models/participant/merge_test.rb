# frozen_string_literal: true

require("test_helper")

class Participant::MergeTest < UnitTestCase
  def setup
    super
    @andrew = participants(:karwowski_participant)
    @dup = Participant.create!(name: "Andy K")
    @dup.add_spelling("Andy Karwowsky")
    @obs = observations(:minimal_unknown_obs)
    @obs.update!(collector: "Andy Karwowsky")
  end

  def test_merge_moves_links_spellings_and_redirects
    link_id = @obs.observation_participants.first.id
    merge!(@dup, @andrew, "Same person")

    assert_equal([@andrew], @obs.reload.participants.to_a)
    assert_equal("Andrew Karwowski", @obs.collector)
    assert(@dup.reload.hidden)
    assert_equal(@andrew, @dup.merged_into)
    assert_equal(@andrew, Participant.matching("Andy Karwowsky"))
    assert_includes(@andrew.reload.spellings.map(&:spelling),
                    "Andy Karwowsky")

    log = merge_log(@andrew)
    assert_equal("Same person", log.note)
    assert_equal([link_id], log.moved_links["links"])
    assert_equal(log.moved_links, merge_log(@dup).moved_links)
  end

  def test_merge_drops_a_link_the_survivor_already_has
    Observation::ParticipantSync.new(@obs).assign!([@andrew, @dup])
    merge!(@dup, @andrew, "Entered twice")

    assert_equal([@andrew], @obs.reload.participants.to_a)
    assert_equal("Andrew Karwowski", @obs.collector)
    assert_equal([{ "observation_id" => @obs.id, "role" => "collected",
                    "source" => "entered" }],
                 merge_log(@andrew).moved_links["dropped"])
  end

  def test_merge_moves_the_account_to_a_survivor_without_one
    rolf_part = participants(:rolf_participant)
    target = Participant.create!(name: "R. Singer")
    merge!(rolf_part, target, "Same person")

    assert_users_equal(rolf, target.reload.user)
    assert_nil(rolf_part.reload.user_id)
    assert_equal(target, Participant.for_user(rolf).current)
  end

  def test_merge_refusals
    assert_refused(@andrew, @andrew)
    rolf_part = participants(:rolf_participant)
    assert_refused(rolf_part, Participant.for_user(mary))
    assert_refused(rolf_part, @andrew)
    merge!(@dup, @andrew, "Same person")
    assert_refused(@dup.reload, rolf_part)
  end

  def test_unmerge_restores_links_spellings_and_visibility
    Observation::ParticipantSync.new(@obs).assign!([@andrew, @dup])
    other = observations(:detailed_unknown_obs)
    other.update!(collector: "Andy Karwowsky")
    merge!(@dup, @andrew, "Same person")

    undo = Participant::Unmerge.new(merged: @dup.reload, note: "Two people")
    undo.unmerge!

    assert_empty(undo.conflicts)
    assert_not(@dup.reload.hidden)
    assert_nil(@dup.merged_into)
    assert_equal([@dup], other.reload.participants.to_a)
    assert_equal("Andy K", other.collector)
    assert_equal([@andrew, @dup].sort_by(&:id),
                 @obs.reload.participants.sort_by(&:id))
    assert_equal(@dup, Participant.matching("Andy Karwowsky"))
    assert_equal("unmerge",
                 @andrew.participant_versions.newest_first.first.event)
  end

  def test_unmerge_lists_links_changed_since_the_merge
    merge!(@dup, @andrew, "Same person")
    @obs.reload.update!(collector: "Someone Else Entirely")

    undo = Participant::Unmerge.new(merged: @dup.reload, note: "Undo")
    undo.unmerge!

    assert_equal([@obs.id], undo.conflicts)
    assert_empty(@obs.reload.participants)
  end

  def test_unmerge_restores_the_account
    rolf_part = participants(:rolf_participant)
    target = Participant.create!(name: "R. Singer")
    merge!(rolf_part, target, "Same person")
    Participant::Unmerge.new(merged: rolf_part.reload, note: "Undo").unmerge!

    assert_users_equal(rolf, rolf_part.reload.user)
    assert_nil(target.reload.user_id)
  end

  def test_unmerge_refuses_an_unmerged_participant
    assert_raises(Participant::Unmerge::Refused) do
      Participant::Unmerge.new(merged: @andrew, note: "x").unmerge!
    end
  end

  def test_split_moves_chosen_spellings_and_observations
    spelling = @dup.spellings.find_by(spelling: "Andy Karwowsky")
    created = Participant::Split.new(
      participant: @dup, name: "Andrea Karwowsky", note: "Two people",
      spelling_ids: [spelling.id], observation_ids: [@obs.id]
    ).split!

    assert_equal([created], @obs.reload.participants.to_a)
    assert_equal("Andrea Karwowsky", @obs.collector)
    assert_equal(created, Participant.matching("Andy Karwowsky"))
    assert_equal("split",
                 created.participant_versions.newest_first.first.event)
    assert_equal("Two people",
                 @dup.participant_versions.newest_first.first.note)
  end

  def test_split_refusals
    assert_raises(Participant::Split::Refused) do
      Participant::Split.new(participant: @dup, name: "", note: "x",
                             observation_ids: [@obs.id]).split!
    end
    assert_raises(Participant::Split::Refused) do
      Participant::Split.new(participant: @dup, name: "New", note: "x").
        split!
    end
  end

  private

  def merge!(merged, survivor, note)
    Participant::Merge.new(merged:, survivor:, note:).merge!
  end

  def merge_log(participant)
    participant.participant_versions.where(event: "merge").last
  end

  def assert_refused(merged, survivor)
    assert_raises(Participant::Merge::Refused) do
      merge!(merged, survivor, "note")
    end
  end
end
