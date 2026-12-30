# frozen_string_literal: true

module Views::Controllers::Projects::Participants
  class Index
    # Everyone attached to the Project, with their account, iNat handle
    # and how many of its Observations name them.
    class People < Views::Base
      prop :project, ::Project
      prop :rows, _Array(::Project::ParticipantRoster::Row)

      def view_template
        h4 { plain(:participants.ti) }
        Table(@rows, id: "project_participants", variant: :striped) do |t|
          identity_columns(t)
          count_columns(t)
        end
      end

      private

      def identity_columns(table)
        table.column(:participant_name.l) { |row| render_name(row) }
        table.column(:participant_account.l) { |row| render_account(row) }
        table.column(:participant_inat_handle.l) do |row|
          row.inat_handle.to_s
        end
      end

      def count_columns(table)
        table.column(:participant_collected.l) do |row|
          render_count(row, row.collected)
        end
        table.column(:participant_identified.l) do |row|
          render_count(row, row.identified)
        end
      end

      def render_name(row)
        if row.participant
          Link(type: :get, name: row.name,
               target: participant_path(row.participant.id))
        else
          plain(row.name)
        end
      end

      def render_account(row)
        return plain("-") unless row.account

        Link(type: :user, user: row.account)
      end

      def render_count(row, count)
        return plain(count.to_s) if count.zero?

        Link(type: :get, name: count.to_s,
             target: observations_path(project: @project.id,
                                       participant: row.participant.id))
      end
    end
  end
end
