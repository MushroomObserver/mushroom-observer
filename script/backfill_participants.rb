#!/usr/bin/env ruby
# frozen_string_literal: true

# Gives every User named as an Observation's collector a Participant,
# and links those Observations to it in the collected role. Then does
# the same for an ID By note linking a User, in the identified role.
# Text with no linked User is left as text until someone confirms who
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
  # [observation id, user id] for each ID By note linking a User whose
  # Participant isn't yet linked to that Observation as identifier.
  class Identifiers
    def missing
      linked = ObservationParticipant.identified.
               joins(:participant).
               pluck(:observation_id, Participant[:user_id]).to_set
      candidates.reject { |pair| linked.include?(pair) }
    end

    private

    def candidates
      Observation.where(Observation[:notes].matches("%Field_Slip_ID_By%")).
        select(:id, :notes).find_each.filter_map do |obs|
          user = user_for(Observation.id_by_note(obs.notes))
          [obs.id, user.id] if user
        end
    end

    def user_for(text)
      ref = text.to_s[Observation::COLLECTOR_USER_MARKUP, 1]
      ref && Observation.user_by_login_or_name(ref.strip)
    end
  end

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
    @new_users = Set.new
    @linked = 0
    @identified = 0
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
    backfill_identifiers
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

    count_new(user) unless participant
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

  def backfill_identifiers
    rows = Identifiers.new.missing.group_by(&:last)
    User.where(id: rows.keys).order(:id).each do |user|
      backfill_identified(user, rows[user.id].map(&:first))
    end
  end

  def backfill_identified(user, obs_ids)
    count_new(user)
    @identified += obs_ids.size
    puts("User #{user.id} (#{user.login}): #{obs_ids.size} ID By notes to link")
    write_identified(user, obs_ids) if @apply
  end

  # Once per User, though a dry run reaches the same new one twice.
  def count_new(user)
    return if Participant.exists?(user_id: user.id) ||
              @new_users.include?(user.id)

    @new_users << user.id
  end

  def write_identified(user, obs_ids)
    participant = Participant.for_user(user)
    now = Time.zone.now
    rows = obs_ids.map do |obs_id|
      { observation_id: obs_id, participant_id: participant.id,
        role: ObservationParticipant.roles[:identified],
        source: ObservationParticipant.sources[:entered],
        created_at: now, updated_at: now }
    end
    rows.each_slice(BATCH) { |batch| ObservationParticipant.insert_all(batch) }
  end

  def progress(done, total)
    return unless (done % PROGRESS_EVERY).zero?

    elapsed = (Time.zone.now - @started).round
    warn("#{done}/#{total} Users, #{elapsed}s, #{@linked} links so far")
  end

  def summarize
    verb = @apply ? "Created" : "Would create"
    puts("#{verb} #{@new_users.size} Participants, " \
         "#{@apply ? "linked" : "link"} #{@linked} collectors and " \
         "#{@identified} ID By notes.")
    return if @apply

    puts("Dry run - nothing written. To apply: " \
         "bin/rails runner script/backfill_participants.rb --apply")
  end
end

ParticipantBackfill.from_argv(ARGV.dup).run if $PROGRAM_NAME == __FILE__
