# frozen_string_literal: true

# A field slip problem the automatic steps left for a Project admin,
# listed on the Project's Slip Review page until someone settles it.
#
# kind "scan": a photo scan read `code` (a slip code) and could not
# attach it to the Observation. kind "citation": the Observation's
# notes cite `code` (an iNat number) and the citation could not be
# linked or imported. One row per Observation, kind and code, so a
# problem met again updates its reason rather than adding a row, and
# stays settled.
class FieldSlipReviewItem < ApplicationRecord
  KINDS = %w[scan citation].freeze

  # The attach results that leave a slip unattached for a reason a
  # person can act on. A clean attach, or a slip the Observation
  # already holds, needs nothing.
  SCAN_REASONS = [:in_use, :occurrence_full, :closed_project,
                  :occurrence_conflict, :invalid,
                  :already_in_an_occurrence, :slip_has_no_occurrence].freeze

  belongs_to :project
  belongs_to :observation
  belongs_to :image, optional: true
  belongs_to :settled_by, class_name: "User", optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :code, :reason, presence: true

  scope :unsettled, -> { where(settled_at: nil) }
  scope :of_kind, ->(kind) { where(kind: kind.to_s) }
  scope :scans, -> { of_kind(:scan) }
  scope :citations, -> { of_kind(:citation) }

  # problem: kind:, code: and reason:.
  def self.record!(project:, observation:, image: nil, **problem)
    return unless project && observation

    item = find_or_initialize_by(observation_id: observation.id,
                                 kind: problem[:kind],
                                 code: problem[:code].to_s)
    item.update!(project: project, reason: problem[:reason].to_s,
                 image: image || item.image)
    item
  end

  # A scan's refusal, filed under the Project the slip was printed for.
  def self.record_scan!(observation:, image:, code:, result:)
    return unless SCAN_REASONS.include?(result)

    slip = FieldSlip.find_by(code: code.to_s.strip.upcase)
    project = slip&.event_project || prefix_project(code)
    record!(project: project, observation: observation, kind: "scan",
            code: code.to_s.strip.upcase, reason: result, image: image)
  end

  def self.prefix_project(code)
    prefix = FieldSlip.prefix_for_code(code.to_s.strip.upcase)
    prefix && Project.find_by(field_slip_prefix: prefix)
  end

  def settle!(user)
    update!(settled_at: Time.zone.now, settled_by: user)
  end
end
