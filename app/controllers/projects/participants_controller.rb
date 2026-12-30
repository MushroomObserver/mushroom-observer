# frozen_string_literal: true

# A Project's Participants tab, for its admins: who is attached to the
# Project, and how much collector review is waiting.
module Projects
  class ParticipantsController < ApplicationController
    include ParticipantAdmin

    def index
      roster = Project::ParticipantRoster.new(@project)
      render(Views::Controllers::Projects::Participants::Index.new(
               project: @project, rows: roster.rows,
               review_count: Project::CollectorReview.new(@project).size,
               conflict_count: Project::CollectorConflicts.new(@project).
                               list.size
             ))
    end
  end
end
