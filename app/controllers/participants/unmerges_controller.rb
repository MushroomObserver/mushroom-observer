# frozen_string_literal: true

# Undo the latest merge of a Participant.
class Participants::UnmergesController < ApplicationController
  include Participants::FindParticipant

  before_action :login_required
  before_action :find_participant!

  def new
    render_new_view
  end

  def create
    note = note_param(:unmerge)
    return render_new_view_invalid if note_missing?(note)

    unmerge = Participant::Unmerge.new(merged: @participant, note:)
    unmerge.unmerge!
    flash_result(unmerge.conflicts)
    redirect_to(participant_path(@participant.id))
  rescue Participant::Unmerge::Refused => e
    flash_error(e.message)
    render_new_view_invalid
  end

  private

  def flash_result(conflicts)
    flash_notice(:participant_unmerged.t(name: @participant.name))
    return if conflicts.empty?

    flash_warning(:participant_unmerge_conflicts.t(ids: conflicts.join(", ")))
  end

  def render_new_view(status: :ok, **render_opts)
    render(Views::Controllers::Participants::Unmerges::New.new(
             participant: @participant
           ), status: status, **render_opts)
  end
end
