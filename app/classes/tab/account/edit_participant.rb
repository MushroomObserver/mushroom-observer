# frozen_string_literal: true

# "Your collector name": the signed-in User's Participant.
class Tab::Account::EditParticipant < Tab::Base
  def title
    :account_participant_link.t
  end

  def path
    account_participant_path
  end
end
