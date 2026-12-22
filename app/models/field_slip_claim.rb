# frozen_string_literal: true

# A Project admin's hold on an Observation's Slip Review rows, so two
# people working down the list do not act on the same one. A claim
# lapses by itself after DURATION; a lapsed claim counts as none.
class FieldSlipClaim < ApplicationRecord
  DURATION = 15.minutes

  belongs_to :observation
  belongs_to :user

  scope :live, -> { where(arel_table[:expires_at].gt(Time.zone.now)) }
  scope :held_by_others, ->(user) { live.where.not(user_id: user.id) }

  def self.holder(observation_id)
    live.includes(:user).find_by(observation_id: observation_id)
  end

  # Claims the Observation for `user`, or renews their claim. Returns
  # nil, changing nothing, when someone else holds a live claim.
  def self.take(observation_id:, user:)
    claim = find_or_initialize_by(observation_id: observation_id)
    return nil if claim.persisted? && claim.live? && claim.user_id != user.id

    claim.update!(user: user, expires_at: DURATION.from_now)
    claim
  rescue ActiveRecord::RecordNotUnique
    nil
  end

  def self.release(observation_id:, user:)
    where(observation_id: observation_id, user_id: user.id).delete_all
  end

  def live? = expires_at.future?
end
