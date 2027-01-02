# frozen_string_literal: true

# Sidebar observations nav: Observations you collected. User-only.
class Tab::Sidebar::Observations::CollectedByYou < Tab::Base
  def initialize(user:)
    super()
    @user = user
  end

  def title
    :app_collected_by_you.t
  end

  def path
    observations_path(collected_by: @user.id)
  end
end
