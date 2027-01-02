# frozen_string_literal: true

# What a Project's Slip Review page lists, as one list a page at a time:
# slip reads that failed, the unsettled problems the scans and the
# citation linker and cited import recorded (FieldSlipReviewItem), and
# slip reads nobody has reviewed, all on the Project's Observations.
class Project::SlipReview
  # Listed in this order: the ones that need a person most come first.
  KINDS = [:failed_read, :scan, :citation, :unreviewed_read].freeze
  NEXT_KINDS = (KINDS - [:failed_read]).freeze

  Row = Data.define(:kind, :record) do
    def read? = [:failed_read, :unreviewed_read].include?(kind)
    delegate :observation, to: :record
  end

  def initialize(project)
    @project = project
  end

  def counts
    @counts ||= KINDS.index_with { |kind| relation(kind).count }
  end

  def total = counts.values.sum

  # Brings the list up to date before it is read: a problem someone
  # fixed elsewhere leaves it, settled with no person, and a claim on
  # an Observation with nothing left listed, or a lapsed one, goes.
  def tidy!
    settle_resolved!
    FieldSlipClaim.where(FieldSlipClaim[:expires_at].lteq(Time.zone.now)).
      delete_all
    FieldSlipClaim.where(observation_id: @project.observations.select(:id)).
      where.not(observation_id: listed_observation_ids).delete_all
  end

  # The live claims on the given rows' Observations, by Observation id.
  def claims_for(rows)
    FieldSlipClaim.live.includes(:user).
      where(observation_id: rows.filter_map { |row| row.observation&.id }).
      index_by(&:observation_id)
  end

  # The first row down the list with a photo to review that this user
  # can claim, claimed for them, for "Save and next". A row someone
  # claims between the query and the claim is passed over.
  def claim_next_row(user:, except_image_id:)
    skipped = [except_image_id]
    while (row = next_row(user:, except_image_ids: skipped))
      return row if row.observation &&
                    FieldSlipClaim.take(observation_id: row.observation.id,
                                        user:)

      skipped << row.record.image_id
    end
  end

  # The first scan, citation or unreviewed read down the list, in list
  # order, whose photo nobody else has claimed. A failed read has no
  # review page, and an item with no photo has nothing to open.
  def next_row(user:, except_image_ids:)
    claimed = ObservationImage.where(
      observation_id: FieldSlipClaim.held_by_others(user).
                      select(:observation_id)
    ).select(:image_id)
    NEXT_KINDS.each do |kind|
      record = relation(kind).where.not(image_id: [nil, *except_image_ids]).
               where.not(image_id: claimed).first
      return Row.new(kind:, record:) if record
    end
    nil
  end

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
    when :failed_read then reads.failed
    when :unreviewed_read then reads.complete
    else items.of_kind(kind)
    end
  end

  def reads
    FieldSlipExtract.unreviewed.where(image_id: project_image_ids).
      includes(image: { observations: { occurrence: :observations } }).
      order(:image_id)
  end

  def project_image_ids
    ObservationImage.
      where(observation_id: @project.observations.select(:id)).
      select(:image_id)
  end

  def listed_observation_ids
    ObservationImage.where(image_id: reads.select(:image_id)).
      pluck(:observation_id) | items.pluck(:observation_id)
  end

  def settle_resolved!
    ids = resolved_scans + resolved_citations
    return if ids.empty?

    FieldSlipReviewItem.where(id: ids).update_all(settled_at: Time.zone.now)
  end

  # A scan whose Observation now holds the slip it read.
  def resolved_scans
    scans = items.scans.pluck(:id, :observation_id, :code)
    held = Observation.where(id: scans.map(&:second)).
           joins(occurrence: :field_slip).pluck(:id, FieldSlip[:code]).to_set
    scans.filter_map { |id, obs, code| id if held.include?([obs, code]) }
  end

  # A citation whose cited iNat copy is now in the Observation's
  # Occurrence.
  def resolved_citations
    cites = items.citations.pluck(:id, :observation_id, :code)
    occurrences = occurrence_ids(cites.map(&:second))
    linked = linked_copies(cites.map(&:third))
    cites.filter_map do |id, obs, code|
      id if linked.include?([code, occurrences[obs]])
    end
  end

  # [iNat number, Occurrence id] for each import copy of these numbers
  # that sits in an Occurrence.
  def linked_copies(inat_ids)
    return Set.new if inat_ids.empty?

    copies = import_copies(inat_ids)
    occurrences = occurrence_ids(copies.map(&:second))
    copies.filter_map do |code, copy|
      [code, occurrences[copy]] if occurrences[copy]
    end.to_set
  end

  def import_copies(inat_ids)
    ExternalLink.import.where(
      target_type: "Observation", external_site: ExternalSite.inaturalist,
      external_id: inat_ids
    ).pluck(:external_id, :target_id)
  end

  def occurrence_ids(observation_ids)
    Observation.where(id: observation_ids).where.not(occurrence_id: nil).
      pluck(:id, :occurrence_id).to_h
  end

  def items
    @project.field_slip_review_items.unsettled.
      includes(observation: { occurrence: :observations }).
      order(:observation_id, :code)
  end
end
