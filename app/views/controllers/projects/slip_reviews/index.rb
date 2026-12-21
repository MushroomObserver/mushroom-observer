# frozen_string_literal: true

# A Project admin's Slip Review page: four sections, each a table of
# up to the review's limit of rows under a heading giving the
# full count.
module Views::Controllers::Projects::SlipReviews
  class Index < Views::FullPageBase
    prop :project, ::Project
    prop :user, ::User
    prop :review, ::Project::SlipReview

    def view_template
      add_project_banner(@project)
      container_class(:wide)

      Help(content: :field_slip_review_help.l)
      section(:field_slip_review_failed_reads, @review.failed_reads,
              :failed_reads_table)
      section(:field_slip_review_scan_problems, @review.scan_items,
              :scan_problems_table)
      section(:field_slip_review_citation_problems, @review.citation_items,
              :citation_problems_table)
      section(:field_slip_review_unreviewed_reads, @review.unreviewed_reads,
              :unreviewed_reads_table)
    end

    private

    # The table method is named for the section id, e.g. scan_problems.
    def section(heading, relation, table)
      count = relation.count
      div(id: table.to_s.delete_suffix("_table")) do
        section_heading(heading, count)
        next if count.zero?

        send(table, relation.limit(@review.limit).to_a)
        showing(count) if count > @review.limit
      end
    end

    def section_heading(heading, count)
      h4(class: "mt-4") { plain(heading.l(count: count)) }
      p { plain(:field_slip_review_none.l) } if count.zero?
    end

    def showing(count)
      p { plain(:field_slip_review_showing.l(shown: @review.limit, count:)) }
    end

    def failed_reads_table(reads)
      Table(reads, variant: :striped) do |t|
        t.column(:field_slip_review_th_observation.l) do |read|
          observation_links(read.image.observations)
        end
        t.column(:field_slip_review_th_error.l) { |read| plain(read.error) }
        t.column(:field_slip_review_th_actions.l) do |read|
          rescan_button(read)
          whitespace
          mark_reviewed_button(read)
        end
      end
    end

    def unreviewed_reads_table(reads)
      Table(reads, variant: :striped) do |t|
        t.column(:field_slip_review_th_observation.l) do |read|
          observation_links(read.image.observations)
        end
        t.column(:field_slip_review_th_actions.l) do |read|
          read_link(read.image_id)
          whitespace
          mark_reviewed_button(read)
        end
      end
    end

    def scan_problems_table(items)
      Table(items, variant: :striped) do |t|
        t.column(:field_slip_review_th_observation.l) do |item|
          observation_links([item.observation])
        end
        t.column(:field_slip_review_th_slip.l) { |item| plain(item.code) }
        t.column(:field_slip_review_th_problem.l) { |item| problem(item) }
        t.column(:field_slip_review_th_actions.l) { |item| scan_actions(item) }
      end
    end

    def citation_problems_table(items)
      Table(items, variant: :striped) do |t|
        t.column(:field_slip_review_th_observation.l) do |item|
          observation_links([item.observation])
        end
        t.column(:field_slip_review_th_inat.l) do |item|
          Link(type: :external, content: item.code,
               path: "#{Inat::Constants::SITE}/observations/#{item.code}")
        end
        t.column(:field_slip_review_th_problem.l) { |item| problem(item) }
        t.column(:field_slip_review_th_actions.l) do |item|
          settle_button(item)
        end
      end
    end

    def scan_actions(item)
      if item.image_id
        read_link(item.image_id)
        whitespace
      end
      settle_button(item)
    end

    def problem(item)
      plain(:"field_slip_review_#{item.kind}_#{item.reason}".l)
    end

    # Each Observation, then the others in its Occurrence: whether the
    # slip landed in the right Occurrence is checked on them.
    def observation_links(observations)
      observations.each_with_index do |obs, index|
        br if index.positive?
        obs_link(obs.id)
        siblings = sibling_ids(obs)
        next if siblings.empty?

        whitespace
        plain("| #{:field_slip_extract_same_occurrence.l}")
        siblings.each do |id|
          whitespace
          obs_link(id)
        end
      end
    end

    def sibling_ids(obs)
      obs.occurrence&.observation_ids.to_a.sort - [obs.id]
    end

    def obs_link(id)
      Link(type: :get, name: id.to_s, target: permanent_observation_path(id))
    end

    def read_link(image_id)
      Link(type: :get, name: :field_slip_review_open_read.l,
           target: edit_image_field_slip_extract_path(image_id))
    end

    def rescan_button(read)
      Button(type: :post, name: :field_slip_extract_retry.l,
             target: image_field_slip_extract_path(read.image_id))
    end

    def mark_reviewed_button(read)
      Button(type: :post, name: :field_slip_review_mark_reviewed.l,
             target: mark_reviewed_project_slip_reviews_path(
               @project.id, image_id: read.image_id
             ))
    end

    def settle_button(item)
      Button(type: :post, name: :field_slip_review_settle.l,
             target: settle_project_slip_review_path(@project.id, item.id))
    end
  end
end
