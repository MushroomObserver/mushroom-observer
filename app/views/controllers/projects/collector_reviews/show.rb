# frozen_string_literal: true

module Views::Controllers::Projects::CollectorReviews
  # One cluster of collector strings from a Project's Observations: the
  # person they seem to name, each string with its Observations and
  # slip reads, and one choice of who the checked strings mean.
  class Show < Views::FullPageBase
    prop :project, ::Project
    prop :group, _Nilable(::Project::ParticipantSuggestions::Group)
    prop :position, Integer
    prop :total, Integer
    prop :entries, _Array(::Project::CollectorReview::Entry)

    def view_template
      container_class(:wide)
      add_project_banner(@project)

      ContentPadded do
        h4 { plain(:collector_review_title.l) }
        render_back
        next render_none unless @group

        render_cluster
      end
    end

    private

    def render_cluster
      render(Pager.new(position: @position, total: @total,
                       path: method(:review_path).to_proc))
      render(Candidate.new(group: @group))
      p(class: "help-note") { plain(:collector_review_help.l) }
      render(ReviewForm.new(form_model, project: @project, group: @group,
                                        entries: @entries,
                                        position: @position,
                                        id: "collector_review_form"))
      render_splits
    end

    def render_back
      p do
        Link(type: :get, name: :collector_review_back.l,
             target: project_participants_path(project_id: @project.id))
      end
    end

    def render_none
      p(id: "collector_review_none") { plain(:participant_suggestions_none.l) }
    end

    def review_path(position)
      project_collector_review_path(project_id: @project.id, n: position)
    end

    def form_model
      FormObject::ParticipantAttach.new(name: @group.default_name,
                                        texts: @group.texts.map(&:first))
    end

    def render_splits
      @entries.select(&:several_people?).each_with_index do |entry, idx|
        form = FormObject::ParticipantSplitText.new(
          text: entry.text, names: names_in(entry.text)
        )
        div(class: "mt-3") do
          render(SplitForm.new(form, project: @project, position: @position,
                                     id: "collector_split_#{idx}"))
        end
      end
    end

    # "Beth and Andrew Karwowski" => "Beth\nAndrew Karwowski", for the
    # admin to correct.
    def names_in(text)
      text.split(::Project::ParticipantSuggestions::SEVERAL_PEOPLE).
        map(&:strip).compact_blank.join("\n")
    end
  end
end
