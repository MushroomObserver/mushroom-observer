# frozen_string_literal: true

# Action-nav for a Participant's page. Deleting outright is for site
# admins in admin mode; everyone else hides.
class Tab::Participant::ShowNav < Tab::Collection
  def initialize(participant:, user:, admin:)
    super()
    @participant = participant
    @user = user
    @admin = admin
  end

  private

  def tabs
    [Tab::Participant::Index.new, *editor_tabs, admin_tab].compact
  end

  def editor_tabs
    return [] unless @participant.can_edit?(@user)

    [Tab::Participant::Edit.new(participant: @participant),
     Tab::Participant::Visibility.new(participant: @participant)]
  end

  def admin_tab
    Tab::Participant::Destroy.new(participant: @participant) if @admin
  end
end
