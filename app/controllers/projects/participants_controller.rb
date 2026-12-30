# frozen_string_literal: true

# A Project's Participants tab, for its admins: who is attached to the
# Project, and the collector text on its Observations waiting to be
# confirmed as someone.
module Projects
  class ParticipantsController < ApplicationController
    before_action :login_required
    before_action :find_project!
    before_action :require_admin!

    def index
      roster = Project::ParticipantRoster.new(@project)
      render(Views::Controllers::Projects::Participants::Index.new(
               project: @project, rows: roster.rows,
               groups: Project::ParticipantSuggestions.new(roster).groups,
               conflicts: Project::CollectorConflicts.new(@project).list,
               user: @user
             ))
    end

    # Settles an Occurrence whose members disagree on the collector:
    # keep one member's Participants, or everyone named, for all.
    def resolve
      form = params.fetch(:resolve, {}).permit(:occurrence_id, :keep)
      rules = conflict_rules(form[:occurrence_id])
      return redirect_with_error(:participant_conflict_gone) unless rules

      rules.resolve!(kept_participants(rules, form[:keep]))
      flash_notice(:participant_conflict_resolved.t)
      redirect_to_tab
    end

    def attach
      form = params.fetch(:attach, {}).permit(:candidate, :name, :new,
                                              texts: [])
      texts = Array(form[:texts]).compact_blank
      participant = attach_target(form)
      return redirect_with_error(:participant_attach_nothing) if texts.empty?
      return redirect_with_error(:participant_attach_no_one) unless participant

      confirmation = Project::ParticipantConfirmation.new(@project)
      confirmation.attach!(texts, participant)
      flash_confirmed(confirmation, participant.name)
      redirect_to_tab
    end

    def distinguish
      form = params.fetch(:distinguish, {}).permit(:text, :other)
      if form[:text].present? && form[:other].present?
        ParticipantDistinction.mark!(form[:text], form[:other], user: @user)
        flash_notice(:participant_distinguished.t(one: form[:text],
                                                  two: form[:other]))
      end
      redirect_to_tab
    end

    def split
      form = params.fetch(:split_text, {}).permit(:text, :names)
      names = form[:names].to_s.split(/[\n;]/).map(&:squish).
              compact_blank
      return redirect_with_error(:participant_split_names_needed) if
        form[:text].blank? || names.size < 2

      split_text(form[:text], names)
    end

    private

    def find_project!
      @project = find_or_goto_index(Project, params[:project_id].to_s)
    end

    def require_admin!
      return if @project.is_admin?(@user) || in_admin_mode?

      flash_error(:permission_denied.t)
      redirect_to(project_path(@project.id))
    end

    def conflict_rules(occurrence_id)
      project_obs = ProjectObservation.where(project_id: @project.id).
                    select(:observation_id)
      occurrence = Occurrence.joins(:observations).
                   where(observations: { id: project_obs }).
                   find_by(id: occurrence_id.to_i)
      return unless occurrence

      rules = Occurrence::CollectorRules.new(occurrence)
      rules if rules.conflicts.any?
    end

    def kept_participants(rules, keep)
      tied = rules.conflicts
      chosen = tied.find { |member| member.observation.id == keep.to_i }
      (chosen ? [chosen] : tied).flat_map(&:links).map(&:participant).uniq
    end

    def attach_target(form)
      return Project::ParticipantConfirmation.named(form[:name]) if
        form[:new].present?

      Project::ParticipantConfirmation.candidate(form[:candidate])
    end

    def split_text(text, names)
      participants = names.map { |n| Project::ParticipantConfirmation.named(n) }
      confirmation = Project::ParticipantConfirmation.new(@project)
      confirmation.split!(text, participants)
      flash_confirmed(confirmation, participants.map(&:name).join(", "))
      redirect_to_tab
    end

    def flash_confirmed(confirmation, name)
      flash_notice(:participant_attached.t(name: name,
                                           count: confirmation.changed))
      return if confirmation.skipped.empty?

      flash_warning(:participant_spellings_kept.t(
                      texts: confirmation.skipped.join(", ")
                    ))
    end

    def redirect_with_error(tag)
      flash_error(tag.t)
      redirect_to_tab
    end

    def redirect_to_tab
      redirect_to(project_participants_path(project_id: @project.id))
    end
  end
end
