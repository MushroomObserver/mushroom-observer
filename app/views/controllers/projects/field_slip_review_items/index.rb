# frozen_string_literal: true

# A Project admin's Slip Review page: how many of each kind of row
# there are, then one paginated table of them all, each row naming its
# kind (Project::SlipReview).
module Views::Controllers::Projects::FieldSlipReviewItems
  class Index < Views::FullPageBase
    Row = ::Project::SlipReview::Row
    TITLE_LENGTH = 60
    COUNT_TAGS = { failed_read: :field_slip_review_failed_reads,
                   scan: :field_slip_review_scan_problems,
                   citation: :field_slip_review_citation_problems,
                   unreviewed_read: :field_slip_review_unreviewed_reads }.
                 freeze

    # Bootstrap's narrow-screen table stops cells wrapping, which turns
    # each row into one long line to scroll along.
    WRAP = { class: "text-wrap" }.freeze

    prop :project, ::Project
    prop :user, ::User
    prop :counts, _Hash(Symbol, Integer)
    prop :rows, _Array(Row)
    # Live claims on the rows' Observations, by Observation id.
    prop :claims, _Hash(Integer, ::FieldSlipClaim), default: -> { {} }
    prop :pagination_data, ::PaginationData
    prop :page, Integer

    def view_template
      add_project_banner(@project)
      add_page_title(:field_slip_review_title.l(title: short_title))
      container_class(:wide)
      add_pagination(@pagination_data)

      Help(content: :field_slip_review_help.l)
      render_counts
      return p { plain(:field_slip_review_none.l) } if @rows.empty?

      PaginatedResults { render_table }
    end

    private

    def short_title = @project.title.strip.truncate(TITLE_LENGTH)

    def render_counts
      ul(id: "slip_review_counts", class: "list-unstyled") do
        COUNT_TAGS.each do |kind, tag|
          li { plain(tag.l(count: @counts[kind])) }
        end
      end
    end

    def render_table
      Table(@rows, variant: :striped, id: "slip_review") do |t|
        t.column(:field_slip_review_th_type.l, **WRAP) do |row|
          plain(kind_label(row))
        end
        t.column(:field_slip_review_th_observation.l, **WRAP) do |row|
          observation_links(observations(row))
        end
        detail_columns(t)
      end
    end

    def detail_columns(table)
      table.column(:field_slip_review_th_code.l, **WRAP) { |row| code(row) }
      table.column(:field_slip_review_th_problem.l, **WRAP) do |row|
        problem(row)
      end
      table.column(:field_slip_review_th_actions.l, **WRAP) do |row|
        div(class: "d-flex flex-wrap gap-2") { actions(row) }
      end
      table.column(:field_slip_review_th_claimed.l) { |row| claim_box(row) }
    end

    def claim_box(row)
      id = row.observation&.id
      return unless id

      render(ClaimForm.new(project: @project, user: @user, observation_id: id,
                           claim: @claims[id], page: @page,
                           row_key: "#{row.kind}_#{row.record.id}"))
    end

    def kind_label(row) = :"field_slip_review_kind_#{row.kind}".l

    def observations(row)
      row.read? ? row.record.image.observations : [row.record.observation]
    end

    def code(row)
      case row.kind
      when :citation then inat_link(row.record.code)
      when :scan then plain(row.record.code)
      else plain(read_code(row.record).to_s)
      end
    end

    def read_code(read) = read.value_for(read.template.code_field)

    def inat_link(number)
      Link(type: :external, content: number,
           path: "#{Inat::Constants::SITE}/observations/#{number}")
    end

    def problem(row)
      case row.kind
      when :failed_read then plain(row.record.error.to_s)
      when :scan, :citation
        plain(:"field_slip_review_#{row.kind}_#{row.record.reason}".l)
      end
    end

    def actions(row)
      case row.kind
      when :failed_read then failed_read_actions(row.record)
      when :unreviewed_read then unreviewed_read_actions(row.record)
      else item_actions(row.record)
      end
    end

    def failed_read_actions(read)
      rescan_button(read)
      mark_reviewed_button(read)
    end

    def unreviewed_read_actions(read)
      read_button(read.image_id)
      mark_reviewed_button(read)
    end

    def item_actions(item)
      read_button(item.image_id, item:) if item.image_id
      settle_button(item)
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

    def read_button(image_id, item: nil)
      Button(type: :get, name: :field_slip_review_open_read.l,
             target: edit_image_field_slip_extract_path(
               image_id, **{ review: @project.id, page: @page,
                             item: item&.id }.compact
             ))
    end

    def rescan_button(read)
      Button(type: :post, name: :field_slip_extract_retry.l,
             target: image_field_slip_extract_path(
               read.image_id, review: @project.id, page: @page
             ))
    end

    def mark_reviewed_button(read)
      Button(type: :patch, name: :field_slip_review_mark_reviewed.l,
             target: project_field_slip_extract_path(@project.id, read.id,
                                                     page: @page))
    end

    def settle_button(item)
      Button(type: :patch, name: :field_slip_review_settle.l,
             target: project_field_slip_review_item_path(@project.id, item.id,
                                                         page: @page))
    end
  end
end
