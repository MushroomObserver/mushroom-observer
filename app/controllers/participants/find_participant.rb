# frozen_string_literal: true

# Finds the Participant a nested Participants controller acts on, and
# checks the note that hiding, merging and splitting require.
module Participants::FindParticipant
  private

  def find_participant!
    @participant = Participant.safe_find(params[:participant_id]) ||
                   flash_error_and_goto_index(Participant,
                                              params[:participant_id])
  end

  def note_param(form)
    params.dig(form, :note).to_s.strip
  end

  def note_missing?(note)
    return false if note.present?

    flash_error(:participant_visibility_note_required.t)
    true
  end
end
