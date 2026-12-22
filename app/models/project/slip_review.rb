# frozen_string_literal: true

# What a Project's Slip Review page lists, as one list a page at a time:
# slip reads that failed, the unsettled problems the scans and the
# citation linker and cited import recorded (FieldSlipReviewItem), and
# slip reads nobody has reviewed, all on the Project's Observations.
class Project::SlipReview
  # Listed in this order: the ones that need a person most come first.
  KINDS = [:failed_read, :scan, :citation, :unreviewed_read].freeze

  Row = Data.define(:kind, :record) do
    def read? = [:failed_read, :unreviewed_read].include?(kind)
  end

  def initialize(project)
    @project = project
  end

  def counts
    @counts ||= KINDS.index_with { |kind| relation(kind).count }
  end

  def total = counts.values.sum

  # The rows from `offset`, at most `limit` of them, reading each kind
  # only as far as the page reaches.
  def rows(offset:, limit:)
    KINDS.each_with_object([]) do |kind, page|
      if offset >= counts[kind]
        offset -= counts[kind]
        next
      end
      break page if page.size >= limit

      records = relation(kind).offset(offset).limit(limit - page.size)
      page.concat(records.map { |record| Row.new(kind:, record:) })
      offset = 0
    end
  end

  private

  def relation(kind)
    case kind
    when :failed_read then reads.where(status: "failed")
    when :unreviewed_read then reads.where(status: "complete")
    else items.where(kind: kind.to_s)
    end
  end

  def reads
    FieldSlipExtract.where(reviewed_at: nil, image_id: project_image_ids).
      includes(image: { observations: { occurrence: :observations } }).
      order(:image_id)
  end

  def project_image_ids
    ObservationImage.
      where(observation_id: @project.observations.select(:id)).
      select(:image_id)
  end

  def items
    @project.field_slip_review_items.unsettled.
      includes(observation: { occurrence: :observations }).
      order(:observation_id, :code)
  end
end
