# frozen_string_literal: true

# "Observations collected by this user": those whose collected
# Participant is the one linked to the account. Title defaults to
# "Collected by {name}"; callers pass `text:` for the same-user case.
class Tab::User::CollectedBy < Tab::Base
  def initialize(user:, text: nil)
    super()
    @user = user
    @text = text
  end

  def title
    @text || :show_user_collected_by.t(name: @user.text_name)
  end

  def path
    observations_path(collected_by: @user.id)
  end

  def alt_title = "collected_by"
end
