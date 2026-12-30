# frozen_string_literal: true

module Views::Controllers::Projects::Participants
  # A Project's Participants tab: everyone attached to the Project, and
  # links to the collector text and collector disagreements waiting for
  # review.
  class Index < Views::FullPageBase
    prop :project, ::Project
    prop :rows, _Array(::Project::ParticipantRoster::Row)
    prop :review_count, Integer, default: 0
    prop :conflict_count, Integer, default: 0

    def view_template
      container_class(:wide)
      content_padding(:panels)
      add_project_banner(@project)

      ContentPadded do
        render_reviews
        render(People.new(project: @project, rows: @rows))
      end
    end

    private

    def render_reviews
      ul(id: "participant_reviews", class: "mb-3") do
        render_review(:collector_review_waiting, @review_count,
                      project_collector_review_path(project_id: @project.id))
        render_review(:collector_conflict_waiting, @conflict_count,
                      project_collector_conflict_path(project_id: @project.id))
      end
    end

    def render_review(tag, count, path)
      li do
        plain(tag.l(count:))
        whitespace
        if count.positive?
          Link(type: :get, name: :collector_review_link.l,
               target: path)
        end
      end
    end
  end
end
