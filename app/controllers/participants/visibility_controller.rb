# frozen_string_literal: true

# Hide or unhide a Participant. Either one needs a note, which goes in
# the change log. A hidden Participant drops out of autocomplete and
# can't be newly attached through the collector field.
class Participants::VisibilityController < ApplicationController
  before_action :login_required

  def edit
    return unless find_participant!

    render_edit_view
  end

  def update
    return unless find_participant!

    note = params.dig(:visibility, :note).to_s.strip
    if note.blank?
      flash_error(:participant_visibility_note_required.t)
      return render_edit_view_invalid
    end

    @participant.hidden ? unhide(note) : hide(note)
    redirect_to(participant_path(@participant.id))
  end

  private

  def find_participant!
    @participant = Participant.safe_find(params[:participant_id]) ||
                   flash_error_and_goto_index(Participant,
                                              params[:participant_id])
  end

  def hide(note)
    @participant.hide!(note:)
    flash_notice(:participant_hidden.t(name: @participant.name))
  end

  def unhide(note)
    @participant.unhide!(note:)
    flash_notice(:participant_unhidden.t(name: @participant.name))
  end

  def render_edit_view(status: :ok, **render_opts)
    render(Views::Controllers::Participants::Visibility::Edit.new(
             participant: @participant
           ), status: status, **render_opts)
  end
end
