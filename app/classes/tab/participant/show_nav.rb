# frozen_string_literal: true

# Action-nav for a Participant's page. A merged Participant offers only
# undoing the merge. Deleting outright is for site admins in admin mode;
# everyone else hides.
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
    if @participant.merged_into
      return [Tab::Participant::Unmerge.new(participant: @participant)]
    end

    [Tab::Participant::Edit, Tab::Participant::Visibility,
     Tab::Participant::Merge, Tab::Participant::Split].
      map { |tab| tab.new(participant: @participant) }
  end

  def admin_tab
    Tab::Participant::Destroy.new(participant: @participant) if @admin
  end
end
