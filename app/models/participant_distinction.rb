# frozen_string_literal: true

# Two names a Project admin marked as different people. Stored in a
# fixed order, lowercased, so either order finds the pair.
class ParticipantDistinction < ApplicationRecord
  belongs_to :user, optional: true

  validates :text_a, :text_b, presence: true

  def self.pair(one, two)
    [one, two].map { |text| ParticipantSpelling.normalize(text).downcase }.sort
  end

  def self.mark!(one, two, user: nil)
    text_a, text_b = pair(one, two)
    find_or_create_by!(text_a:, text_b:) { |row| row.user = user }
  end

  # Every marked pair among these names, as a Set of sorted pairs.
  def self.pairs_among(texts)
    texts = texts.map { |text| ParticipantSpelling.normalize(text).downcase }
    where(text_a: texts, text_b: texts).pluck(:text_a, :text_b).to_set
  end
end
