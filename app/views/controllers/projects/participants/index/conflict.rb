# frozen_string_literal: true

module Views::Controllers::Projects::Participants
  class Index
    # An Occurrence whose Observations, from equally strong sources,
    # name different collectors: each side, with a choice to keep it,
    # keep everyone named, or merge two Participants that are one
    # person.
    class Conflict < Views::Base
      prop :project, ::Project
      prop :conflict, ::Project::CollectorConflicts::Conflict

      def view_template
        Panel(id: "participant_conflict_#{occurrence_id}",
              class: "participant-conflict") do |panel|
          panel.with_heading { render_heading }
          panel.with_body do
            render_sides
            render_keep_all
          end
        end
      end

      private

      def occurrence_id = @conflict.occurrence_id

      def render_heading
        Link(type: :get,
             name: :participant_conflict_heading.l(id: occurrence_id),
             target: occurrence_path(occurrence_id))
      end

      def render_sides
        Table(@conflict.tied,
              id: "participant_conflict_#{occurrence_id}_sides") do |t|
          t.column(:observation.ti) { |member| render_observation(member) }
          t.column(:collector.ti) { |member| render_collectors(member) }
          t.column(:participant_conflict_source.l) do |member|
            :"participant_source_#{member.source}".l
          end
          t.column("") { |member| render_keep(member) }
        end
      end

      def render_observation(member)
        obs = member.observation
        Link(type: :get, name: obs.id.to_s, target: observation_path(obs.id))
      end

      def render_collectors(member)
        member.links.map(&:participant).each_with_index do |person, idx|
          plain(", ") if idx.positive?
          Link(type: :get, name: person.name,
               target: participant_path(person.id))
        end
        render_same_person(member)
      end

      # Merging is offered against the first side, one Participant each.
      def render_same_person(member)
        first = @conflict.tied.first
        return if member == first
        return unless member.links.one? && first.links.one?

        whitespace
        Link(type: :get, name: :participant_conflict_same.l,
             target: new_participant_merge_path(
               participant_id: member.links.first.participant_id,
               into: first.links.first.participant_id
             ))
      end

      def render_keep(member)
        render(ResolveForm.new(
                 FormObject::ParticipantResolve.new(
                   occurrence_id:, keep: member.observation.id
                 ),
                 project: @project, label: :participant_conflict_keep.l,
                 id: "participant_keep_#{member.observation.id}"
               ))
      end

      def render_keep_all
        div(class: "mt-2") do
          render(ResolveForm.new(
                   FormObject::ParticipantResolve.new(occurrence_id:),
                   project: @project, label: :participant_conflict_keep_all.l,
                   id: "participant_keep_all_#{occurrence_id}"
                 ))
        end
      end
    end
  end
end
