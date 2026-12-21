# frozen_string_literal: true

# What a Project's Slip Review page lists: slip reads that failed or
# that nobody has reviewed, on the Project's Observations, and the
# unsettled problems the scans, the citation linker and the cited
# import recorded for it (FieldSlipReviewItem).
class Project::SlipReview
  # Rows shown per section; the heading gives the full count.
  LIMIT = 100

  attr_reader :project, :limit

  def initialize(project, limit: LIMIT)
    @project = project
    @limit = limit
  end

  def failed_reads = reads.where(status: "failed")
  def unreviewed_reads = reads.where(status: "complete")

  def scan_items = items.where(kind: "scan")
  def citation_items = items.where(kind: "citation")

  private

  def reads
    FieldSlipExtract.where(reviewed_at: nil, image_id: project_image_ids).
      includes(image: { observations: :occurrence }).order(:image_id)
  end

  def project_image_ids
    ObservationImage.
      where(observation_id: @project.observations.select(:id)).
      select(:image_id)
  end

  def items
    @project.field_slip_review_items.unsettled.
      includes(observation: :occurrence).order(:observation_id, :code)
  end
end
