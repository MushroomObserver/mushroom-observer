# frozen_string_literal: true

# Split a Participant that is two people: a new Participant takes the
# chosen spellings and Observations.
class Participants::SplitsController < ApplicationController
  include Participants::FindParticipant

  before_action :login_required
  before_action :find_participant!

  def new
    render_new_view
  end

  def create
    note = note_param(:split)
    return render_new_view_invalid if note_missing?(note)

    created = Participant::Split.new(participant: @participant, note:,
                                     **split_params).split!
    flash_notice(:participant_split_done.t(name: created.name))
    redirect_to(participant_path(created.id))
  rescue Participant::Split::Refused => e
    flash_error(e.message)
    render_new_view_invalid
  end

  private

  def split_params
    form = params.fetch(:split, {}).
           permit(:name, :observation_ids, spelling_ids: [])
    { name: form[:name].to_s,
      spelling_ids: Array(form[:spelling_ids]).compact_blank,
      observation_ids: form[:observation_ids].to_s.scan(/\d+/) }
  end

  def render_new_view(status: :ok, **render_opts)
    render(Views::Controllers::Participants::Splits::New.new(
             participant: @participant
           ), status: status, **render_opts)
  end
end
