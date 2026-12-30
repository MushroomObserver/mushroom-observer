# frozen_string_literal: true

# The Observations in an Occurrence are one specimen, so their
# collected Participants should agree. Where they don't, the link from
# the strongest source wins:
#
# * A member whose collector came only from its iNat login, while a
#   stronger source names someone else, loses its collected link.
# * Any other weaker member takes the winning Participants, keeping its
#   own source, so a later change to the winner reaches it too.
# * Members tied at the strongest source but naming different people
#   are a conflict for a person to settle; nothing changes for them.
#
# Every link change goes in the Participants' change log.
class Occurrence::CollectorRules
  Member = Data.define(:observation, :links) do
    def participant_ids = links.map(&:participant_id).sort

    def source
      links.min_by { |l| ObservationParticipant.source_rank(l.source) }.source
    end

    def rank = ObservationParticipant.source_rank(source)
    def login_only? = links.all?(&:inat_login?)
  end

  # `members` may be given, already loaded, to check many Occurrences
  # without a query each.
  def initialize(occurrence, members: nil)
    @occurrence = occurrence
    @members = members
  end

  def apply!
    winners = strongest
    return if winners.empty? || conflict?(winners)

    (members - winners).each do |member|
      next if member.participant_ids == winners.first.participant_ids

      settle(member, winners.first)
    end
  end

  # Settles a conflict: every member gets these Participants, each
  # keeping its own source.
  def resolve!(participants)
    members.each do |member|
      Observation::ParticipantSync.new(member.observation).
        assign!(participants, source: member.source)
    end
  end

  # Members tied at the strongest source but naming different people.
  def conflicts
    winners = strongest
    conflict?(winners) ? winners : []
  end

  def members
    @members ||= @occurrence.observations.order(:id).filter_map do |obs|
      Member.new(observation: obs, links: links[obs.id]) if links[obs.id]
    end
  end

  private

  def links
    @links ||= ObservationParticipant.collected.
               where(observation_id: @occurrence.observations.select(:id)).
               includes(:participant).order(:id).group_by(&:observation_id)
  end

  def strongest
    best = members.filter_map(&:rank).min
    members.select { |member| member.rank == best }
  end

  def conflict?(winners)
    winners.map(&:participant_ids).uniq.many?
  end

  def settle(member, winner)
    sync = Observation::ParticipantSync.new(member.observation)
    if member.login_only?
      sync.assign!([])
    else
      sync.assign!(winner.links.map(&:participant), source: member.source)
    end
  end
end
