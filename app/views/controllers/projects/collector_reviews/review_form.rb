# frozen_string_literal: true

module Views::Controllers::Projects::CollectorReviews
  # The strings of one cluster, each with its Observations and slip
  # reads, and one choice: the checked strings mean the suggested
  # person, or a new Participant by the name given.
  class ReviewForm < ::Components::ApplicationForm
    SLIPS_SHOWN = 10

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

    # Each name labels its checkbox. A string naming several people is
    # split below, not attached.
    def render_text(entry)
      if entry.several_people?
        plain(entry.text)
        whitespace
        return plain(:collector_review_several.l)
      end

      idx = @entries.index(entry)
      hidden_field("attach[all][]", value: entry.text,
                                    id: "collector_review_all_#{idx}")
      checkbox_field(:texts, label: false) do |cb|
        cb.option(entry.text, id: "collector_review_text_#{idx}") do
          ERB::Util.html_escape(entry.text)
        end
      end
    end

    def render_observations(entry)
      ids = entry.observation_ids
      return plain("0") if ids.empty?

      Link(type: :get, name: ids.size.to_s,
           target: observations_path(id_in_set: ids))
    end

    # Each slip read by its slip code.
    def render_slips(entry)
      slips = entry.slips
      slips.first(SLIPS_SHOWN).each_with_index do |slip, idx|
        plain(", ") if idx.positive?
        Link(type: :get, name: slip_name(slip),
             target: edit_image_field_slip_extract_path(slip.image_id))
      end
      render_more_slips(slips.size - SLIPS_SHOWN)
    end

    def slip_name(slip)
      slip.code || :collector_review_slip.l(id: slip.observation_id)
    end

    def render_more_slips(count)
      return unless count.positive?

      whitespace
      plain(:collector_review_more_slips.l(count:))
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
