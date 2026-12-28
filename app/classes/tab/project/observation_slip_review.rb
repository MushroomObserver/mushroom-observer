# frozen_string_literal: true

# Admin-only observation sub-tab linking to the Project's Slip Review
# page (Project::SlipReview).
class Tab::Project::ObservationSlipReview < Tab::Base
  def initialize(project:)
    super()
    @project = project
  end

  def title = :field_slip_review_tab.l
  def path = project_field_slip_review_items_path(@project.id)
  def alt_title = "slip_review"
end
