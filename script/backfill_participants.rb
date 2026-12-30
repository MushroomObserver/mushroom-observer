#!/usr/bin/env ruby
# frozen_string_literal: true

# Gives every User named as an Observation's collector a Participant,
# and links those Observations to it in the collected role. Collector
# text with no linked User is left as text until someone confirms who
# it is. Safe to re-run: existing Participants and links are kept.
#
# A link's source is "owner default" where the collector is the
# Observation's owner, since the record can't tell a default from a
# choice, and "entered" where it names someone else. The links are
# written in bulk and skip the change log, which would otherwise gain
# a row per Observation.
#
#   bin/rails runner script/backfill_participants.rb
#   bin/rails runner script/backfill_participants.rb --apply
class ParticipantBackfill
  USAGE = "Usage: bin/rails runner script/backfill_participants.rb [--apply]"
  BATCH = 1000
  PROGRESS_EVERY = 100

  def self.from_argv(argv)
    apply = argv.delete("--apply").present?
    abort("#{USAGE}\nUnrecognized: #{argv.join(" ")}") if argv.any?

    new(apply: apply)
  end

  def initialize(apply:)
    @apply = apply
    @created = 0
    @linked = 0
    @started = Time.zone.now
  end

  def run
    puts(@apply ? "APPLYING changes." : "DRY RUN.")
    user_ids = collector_user_ids
    puts("#{user_ids.size} Users are named as collectors.")
    User.where(id: user_ids).order(:id).each_with_index do |user, index|
      backfill(user)
      progress(index + 1, user_ids.size)
    end
    summarize
  end

  private

  def collector_user_ids
    Observation.where.not(collector_user_id: nil).distinct.
      order(:collector_user_id).pluck(:collector_user_id)
  end

  def backfill(user)
    participant = Participant.find_by(user_id: user.id)
    missing = unlinked_observations(user, participant)
    return if participant && missing.empty?

    @created += 1 unless participant
    @linked += missing.size
    puts("User #{user.id} (#{user.login}): Participant " \
         "#{participant ? participant.id : "new"}, " \
         "#{missing.size} Observations to link")
    write(user, participant, missing) if @apply
  end

  # [observation id, owner id] for this collector's Observations with no
  # collected link to the Participant yet.
  def unlinked_observations(user, participant)
    scope = Observation.where(collector_user_id: user.id)
    if participant
      linked = ObservationParticipant.collected.
               where(participant_id: participant.id).select(:observation_id)
      scope = scope.where.not(id: linked)
    end
    scope.order(:id).pluck(:id, :user_id)
  end

  def write(user, participant, missing)
    participant ||= Participant.for_user(user)
    now = Time.zone.now
    missing.each_slice(BATCH) do |rows|
      ObservationParticipant.insert_all(
        rows.map do |obs_id, owner_id|
          link(obs_id, owner_id, user, participant, now)
        end
      )
    end
  end

  def link(obs_id, owner_id, user, participant, now)
    source = owner_id == user.id ? :owner_default : :entered
    { observation_id: obs_id, participant_id: participant.id,
      role: ObservationParticipant.roles[:collected],
      source: ObservationParticipant.sources[source],
      created_at: now, updated_at: now }
  end

  def progress(done, total)
    return unless (done % PROGRESS_EVERY).zero?

    elapsed = (Time.zone.now - @started).round
    warn("#{done}/#{total} Users, #{elapsed}s, #{@linked} links so far")
  end

  def summarize
    verb = @apply ? "Created" : "Would create"
    puts("#{verb} #{@created} Participants and " \
         "#{@apply ? "linked" : "link"} #{@linked} Observations.")
    return if @apply

    puts("Dry run - nothing written. To apply: " \
         "bin/rails runner script/backfill_participants.rb --apply")
  end
end

ParticipantBackfill.from_argv(ARGV.dup).run if $PROGRAM_NAME == __FILE__
