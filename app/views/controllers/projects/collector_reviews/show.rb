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
      return render_split if @group.several_people?

      render(Candidate.new(group: @group))
      p(class: "help-note") { plain(:collector_review_help.l) }
      render(ReviewForm.new(form_model, project: @project, group: @group,
                                        entries: @entries,
                                        position: @position,
                                        id: "collector_review_form"))
    end

    # A string naming several people: each line of the split becomes a
    # collector of its Observations.
    def render_split
      p(class: "help-note") { plain(:collector_review_split_help.l) }
      render(EntryTable.new(entries: @entries))
      render(SplitForm.new(split_model, project: @project,
                                        position: @position,
                                        id: "collector_split"))
    end

    def split_model
      text = @entries.first.text
      names = ::Project::ParticipantSuggestions.names_in(text)
      FormObject::ParticipantSplitText.new(text:, names: names.join("\n"))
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
  end
end
