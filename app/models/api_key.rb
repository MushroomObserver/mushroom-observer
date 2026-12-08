# frozen_string_literal: true

class APIKey < AbstractModel
  belongs_to :user
  before_create :provide_defaults

  scope :order_by_default,
        -> { order_by(::Query::APIKeys.default_order) }
  scope :notes_has,
        ->(phrase) { search_columns(APIKey[:notes], phrase) }

  KEY_LENGTH = 32

  def self.show_controller
    "/account"
  end

  def self.index_action
    :api_keys
  end

  def provide_defaults
    self.created_at ||= Time.zone.now
    self.verified ||= nil
    self.last_used ||= nil
    self.num_uses ||= 0
    # user_id is already set by AbstractModel#set_user_and_autolog
    # (a before_create callback that runs before this one).
    self.key ||= self.class.new_key
    self.notes ||= ""
  end

  def touch!
    update!(
      last_used: Time.zone.now,
      num_uses: num_uses + 1
    )
  end

  def verify!
    update!(
      verified: Time.zone.now
    )
  end

  # The key MO presents when it calls API2 for a user in-process.
  # API2 refuses an unverified key, so finding and verifying are one
  # step here: a caller that created a key without verifying it left
  # every image upload of an unattended import failing (#5845).
  def self.find_or_create_verified(user:, notes:)
    key = find_by(user: user, notes: notes) ||
          create!(user: user, notes: notes)
    key.verify! if key.verified.nil?
    key
  end

  def self.new_key
    result = String.random(KEY_LENGTH)
    result = String.random(KEY_LENGTH) while find_by(key: result)
    result
  end

  validate :check_key
  def check_key
    other = self.class.find_by(key: key)
    if other && other.id != id
      # This should never happen.
      errors.add(:key, :account_api_keys_duplicate_key)
    end
    errors.add(:notes, :account_api_keys_no_notes) if notes.blank?
  end
end
