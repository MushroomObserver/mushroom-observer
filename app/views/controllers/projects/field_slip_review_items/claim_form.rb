# frozen_string_literal: true

# A Slip Review row's Claimed box, which submits as soon as it changes.
# Checked and disabled while someone else holds the claim; checked and
# open to unchecking while the viewer holds it.
module Views::Controllers::Projects::FieldSlipReviewItems
  class ClaimForm < ::Components::ApplicationForm
    prop :project, ::Project
    prop :user, ::User
    prop :observation_id, Integer
    prop :claim, _Nilable(::FieldSlipClaim)
    prop :page, Integer
    # Unique per row, for the element ids: rows can share an Observation.
    prop :row_key, String

    # Unticking the viewer's claim deletes it; ticking creates one.
    def initialize(claim:, **attrs)
      mine = claim && claim.user_id == attrs[:user].id
      super(FormObject::SlipReviewClaim.new(claimed: claim.present?),
            claim: claim, class: "mb-0", method: mine ? :delete : :post,
            id: "claim_#{attrs[:row_key]}",
            data: { controller: "autosubmit", autosubmit_delay_value: "0" },
            **attrs)
    end

    def view_template
      super do
        hidden_field("observation_id", value: @observation_id,
                                       id: "#{dom_prefix}_obs")
        hidden_field("page", value: @page, id: "#{dom_prefix}_page")
        checkbox_field(:claimed, label: false, disabled: others?,
                                 id: "#{dom_prefix}_box",
                                 aria: { label: claimed_label },
                                 data: { action: "change->autosubmit#submit" })
        render_holder if others?
      end
    end

    def form_action
      if mine?
        project_field_slip_claim_path(@project.id, @claim.id)
      else
        project_field_slip_claims_path(@project.id)
      end
    end

    private

    def dom_prefix = "claim_#{@row_key}"

    def claimed_label = :field_slip_review_th_claimed.l

    def mine? = @claim && @claim.user_id == @user.id
    def others? = @claim.present? && !mine?

    def render_holder
      small do
        plain(:field_slip_review_claimed_by.l(
                user: @claim.user.login,
                time: @claim.expires_at.strftime("%H:%M")
              ))
      end
    end
  end
end
