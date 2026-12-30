# frozen_string_literal: true

module Views::Controllers::Projects::CollectorReviews
  # The strings of one cluster, each with its Observations and slip
  # reads, and one choice: the checked strings mean the suggested
  # person, or a new Participant by the name given.
  class ReviewForm < ::Components::ApplicationForm
    include EntryCells

    prop :project, ::Project
    prop :group, ::Project::ParticipantSuggestions::Group
    prop :entries, _Array(::Project::CollectorReview::Entry)
    prop :position, Integer

    def view_template
      hidden_field("n", value: @position, id: "collector_review_n")
      render_table
      render_candidate if @group.candidate
      text_field(:name, label: :collector_review_new_name.l)
      submit(:collector_review_create.l, name: "attach[new]")
    end

    private

    def render_table
      Table(@entries, variant: :striped, id: "collector_review_entries") do |t|
        t.column(:collector_review_text.l) { |entry| render_text(entry) }
        t.column(:observations.ti) { |entry| render_observations(entry) }
        t.column(:collector_review_slips.l) { |entry| render_slips(entry) }
      end
    end

    # Each name labels its checkbox.
    def render_text(entry)
      idx = @entries.index(entry)
      hidden_field("attach[all][]", value: entry.text,
                                    id: "collector_review_all_#{idx}")
      checkbox_field(:texts, label: false) do |cb|
        cb.option(entry.text, id: "collector_review_text_#{idx}") do
          ERB::Util.html_escape(entry.text)
        end
      end
    end

    def render_candidate
      hidden_field(:candidate, value: candidate_key)
      submit(:collector_review_attach.l(name: @group.candidate.name),
             name: "attach[use]", class: "mb-3")
    end

    def candidate_key
      row = @group.candidate
      row.participant ? "p#{row.participant.id}" : "u#{row.user.id}"
    end

    def form_action
      project_collector_review_path(project_id: @project.id)
    end
  end
end
