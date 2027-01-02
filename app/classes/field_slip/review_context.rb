# frozen_string_literal: true

class FieldSlip
  # Where a read's review page was opened from and who holds the read's
  # Observation (see FieldSlipClaim). `project` is set only when the
  # page was opened from that Project's Slip Review list by one of its
  # admins, which is what offers "Save and next" and the way back.
  # `item` is the list's scan or citation row the page was opened for,
  # which saving the read settles.
  class ReviewContext
    attr_reader :project, :page, :claim, :item

    def self.for(user:, observation:, project_id: nil, page: nil, item: {})
      project = Project.find_by(id: project_id)
      project = nil unless project&.is_admin?(user) &&
                           project.observations.exists?(id: observation.id)
      new(user:, observation:, project:, page: page.to_i.nonzero?,
          item: listed_item(project, **item))
    end

    # item: the id the page was opened with and the image it shows. An
    # item that is settled, or is for another photo, is ignored.
    def self.listed_item(project, id: nil, image_id: nil)
      return nil unless project && id

      project.field_slip_review_items.unsettled.find_by(id:, image_id:)
    end

    def initialize(user:, observation:, project: nil, page: nil, item: nil)
      @user = user
      @observation = observation
      @project = project
      @page = page
      @item = item
    end

    def from_list? = @project.present?

    # What a link or button carries to stay on the list.
    def list_params
      return {} unless from_list?

      { review: @project.id, page: @page, item: @item&.id }.compact
    end

    # Opening a read from the list claims it, unless someone else has.
    def claim!
      FieldSlipClaim.take(observation_id: @observation.id, user: @user) if
        from_list?
      @claim = FieldSlipClaim.holder(@observation.id)
    end

    def claimed_by_other? = @claim.present? && @claim.user_id != @user.id

    # The Project whose list a Release returns to.
    def release_project
      @project || @observation.projects.detect { |p| p.is_admin?(@user) }
    end
  end
end
