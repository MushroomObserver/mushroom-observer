# frozen_string_literal: true

module Views::Controllers::Participants
  class Show
    # The Participant's change log, newest first: when, who, what kind
    # of change, the note where one was required, and what changed.
    class ChangeLog < Views::Base
      prop :versions, _Array(::ParticipantVersion)
      prop :users, _Hash(Integer, ::User), default: -> { {} }

      def view_template
        h4(class: "mt-3") { plain(:participant_change_log.l) }
        return p { plain(:participant_change_log_empty.l) } if @versions.empty?

        render_table
      end

      private

      def render_table
        Table(@versions, id: "participant_log", variant: :striped) do |t|
          t.column(:date.ti) { |v| v.created_at.web_time }
          t.column(:user.ti) { |v| render_user(v) }
          t.column(:participant_log_event.l) { |v| event_label(v) }
          t.column(:participant_log_details.l) { |v| render_details(v) }
        end
      end

      def render_user(version)
        user = @users[version.whodunnit.to_i]
        user ? Link(type: :user, user: user) : plain("-")
      end

      def event_label(version)
        :"participant_event_#{event_key(version)}".l
      end

      def event_key(version)
        case version.item_type
        when "ParticipantSpelling" then "spelling_#{version.event}"
        when "ObservationParticipant" then "link_#{version.event}"
        else version.event
        end
      end

      def render_details(version)
        div { render_summary(version) }
        return if version.note.blank?

        div(class: "participant-log-note") do
          plain(append_colon(:participant_log_note.l) + version.note)
        end
      end

      def render_summary(version)
        attrs = version_attributes(version)
        case version.item_type
        when "ParticipantSpelling" then plain(attrs["spelling"].to_s)
        when "ObservationParticipant" then render_link_summary(attrs)
        else plain(field_changes(version))
        end
      end

      # The record's attributes after a create, before a destroy.
      def version_attributes(version)
        changes = version.changeset.transform_values(&:last)
        return changes unless version.event == "destroy"

        version.object.is_a?(String) ? JSON.parse(version.object) : {}
      end

      def render_link_summary(attrs)
        obs_id = attrs["observation_id"]
        Link(type: :get, name: "#{:observation.ti} #{obs_id}",
             target: permanent_observation_path(id: obs_id))
        whitespace
        plain("(#{attrs["role"]}, #{attrs["source"]})")
      end

      def field_changes(version)
        version.changeset.except("created_at", "id").map do |field, (from, to)|
          "#{field}: #{from.presence || "-"} > #{to.presence || "-"}"
        end.join("; ")
      end
    end
  end
end
