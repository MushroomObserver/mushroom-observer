# frozen_string_literal: true

# Merge a Participant into another: the same individual entered twice.
class Participants::MergesController < ApplicationController
  include Participants::FindParticipant

  before_action :login_required
  before_action :find_participant!

  def new
    render_new_view
  end

  def create
    note = note_param(:merge)
    return render_new_view_invalid if note_missing?(note)

    survivor = find_survivor
    return render_new_view_invalid unless survivor

    merge(survivor, note)
  end

  private

  def find_survivor
    text = params.dig(:merge, :into).to_s.strip
    survivor = if text.match?(/\A\d+\z/)
                 Participant.safe_find(text)
               else
                 Participant.matching(text)
               end
    flash_error(:participant_merge_not_found.t(name: text)) unless survivor
    survivor
  end

  def merge(survivor, note)
    survivor = Participant::Merge.new(merged: @participant, survivor:,
                                      note:).merge!
    flash_notice(:participant_merged.t(name: @participant.name,
                                       into: survivor.name))
    redirect_to(participant_path(survivor.id))
  rescue Participant::Merge::Refused => e
    flash_error(e.message)
    render_new_view_invalid
  end

  def render_new_view(status: :ok, **render_opts)
    render(Views::Controllers::Participants::Merges::New.new(
             participant: @participant, into: params.permit(:into)[:into]
           ), status: status, **render_opts)
  end
end
