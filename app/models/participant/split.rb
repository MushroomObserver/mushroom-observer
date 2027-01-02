# frozen_string_literal: true

# Splits a Participant: one record that is two people. A new
# Participant takes the chosen spellings and the links to the chosen
# Observations; both log the event with what moved, so a mistaken split
# is undone by merging back.
class Participant::Split
  class Refused < StandardError; end

  attr_reader :created

  def initialize(participant:, name:, note:, spelling_ids: [],
                 observation_ids: [])
    @participant = participant
    @name = name.to_s.squish
    @note = note
    @spelling_ids = spelling_ids.map(&:to_i)
    @observation_ids = observation_ids.map(&:to_i)
  end

  def split!
    refuse_if_empty
    Participant.transaction do
      @created = Participant.create!(name: @name)
      mover = Participant::LinkMover.new(from: @participant, to: @created)
      mover.move_spellings(@participant.spellings.where(id: @spelling_ids))
      mover.move_links(@participant.observation_participants.
                       where(observation_id: @observation_ids))
      record_and_rebuild(mover)
    end
    @created
  end

  private

  def refuse_if_empty
    raise(Refused.new(:participant_split_name_required.l)) if @name.blank?
    return if @spelling_ids.any? || @observation_ids.any?

    raise(Refused.new(:participant_split_nothing_chosen.l))
  end

  def record_and_rebuild(mover)
    moved = mover.record
    @created.save_event!("split", note: @note, moved:)
    @participant.save_event!("split", note: @note, moved:)
    mover.rebuild_collectors!
  end
end
