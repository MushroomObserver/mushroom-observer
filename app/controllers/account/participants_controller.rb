# frozen_string_literal: true

# The signed-in User's Participant: its edit page, or a new-Participant
# form already linked to the account when there is none yet.
module Account
  class ParticipantsController < ApplicationController
    before_action :login_required

    def show
      participant = Participant.find_by(user_id: @user.id)
      return redirect_to(edit_participant_path(participant.id)) if participant

      render(Views::Controllers::Participants::New.new(
               participant: Participant.new(user: @user,
                                            name: @user.name.presence ||
                                                  @user.login)
             ))
    end
  end
end
