# frozen_string_literal: true

# Everyone attached to a Project, for its Participants tab: members,
# admins and the Users its aliases name, plus every Participant linked
# to the Project's Observations, with counts by role. Also the
# collector text on its Observations that no Participant claims yet.
class Project::ParticipantRoster
  Row = Struct.new(:participant, :user, :collected, :identified) do
    def name = participant&.name || user.unique_text_name
    def account = participant ? participant.user : user
    def inat_handle = participant ? participant.inat_handle : user.inat_username
  end

  def initialize(project)
    @project = project
  end

  def rows
    @rows ||= (participant_rows + user_rows).sort_by { |row| row.name.downcase }
  end

  # Collector text => the number of the Project's Observations that
  # show it with no collected Participant.
  def unresolved
    @unresolved ||=
      @project.observations.where.not(collector: [nil, ""]).
      where.not(id: ObservationParticipant.collected.select(:observation_id)).
      group(:collector).count
  end

  # Alias name (lowercased) => the User it names.
  def alias_users
    @alias_users ||= ProjectAlias.where(project: @project, target_type: "User").
                     includes(:target).
                     to_h { |row| [row.name.downcase, row.target] }
  end

  private

  def counts
    @counts ||= ObservationParticipant.
                where(observation_id: @project.observations.select(:id)).
                group(:participant_id, :role).count
  end

  def participant_rows
    @participant_rows ||=
      Participant.where(id: counts.keys.map(&:first).uniq).
      includes(:user, :spellings).map do |part|
        Row.new(part, part.user, count(part, "collected"),
                count(part, "identified"))
      end
  end

  def count(participant, role)
    counts[[participant.id, role]].to_i
  end

  # Members, admins and alias Users with no link on the Project yet.
  def user_rows
    users = unlinked_project_users
    existing = Participant.where(user_id: users.map(&:id)).
               includes(:user, :spellings).index_by(&:user_id)
    users.map { |user| Row.new(existing[user.id], user, 0, 0) }
  end

  def unlinked_project_users
    linked = participant_rows.filter_map { |row| row.participant.user_id }
    project_users.reject { |user| linked.include?(user.id) }
  end

  def project_users
    group_ids = [@project.admin_group_id, @project.user_group_id]
    members = User.joins(:user_groups).
              where(user_groups: { id: group_ids }).distinct.to_a
    (members + alias_users.values).compact.uniq
  end
end
