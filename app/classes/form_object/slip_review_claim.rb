# frozen_string_literal: true

# One Slip Review row's Claimed box (see FieldSlipClaim).
class FormObject::SlipReviewClaim < FormObject::Base
  attribute :claimed, :boolean, default: false
end
