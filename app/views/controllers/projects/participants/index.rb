# frozen_string_literal: true

module Views::Controllers::Projects::Participants
  # A Project's Participants tab: everyone attached to the Project, then
  # the collector strings on its Observations grouped into suggestions
  # to confirm.
  class Index < Views::FullPageBase
    prop :project, ::Project
    prop :rows, _Array(::Project::ParticipantRoster::Row)
    prop :groups, _Array(::Project::ParticipantSuggestions::Group)
    prop :user, _Nilable(::User), default: nil

    def view_template
      container_class(:wide)
      content_padding(:panels)
      add_project_banner(@project)

      ContentPadded do
        render(People.new(project: @project, rows: @rows))
        render_suggestions
      end
    end

    private

    def render_suggestions
      h4(class: "mt-4") { plain(:participant_suggestions.l) }
      if @groups.empty?
        p(id: "participant_suggestions_none") do
          plain(:participant_suggestions_none.l)
        end
        return
      end

      p { plain(:participant_suggestions_help.l) }
      @groups.each_with_index do |group, idx|
        render(Suggestion.new(project: @project, group:, index: idx))
      end
    end
  end
end
