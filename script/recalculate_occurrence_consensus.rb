#!/usr/bin/env ruby
# frozen_string_literal: true

# Recalculates the consensus of every Occurrence whose Observations
# show different Names. Observations that joined an Occurrence without
# a recalculation kept the consensus of their Namings alone. Safe to
# re-run: a recalculation only applies the consensus the shared
# Namings already give, and an Occurrence that agrees is skipped. Each
# change is logged on the Observation; no consensus-change mail is sent.
#
#   bin/rails runner script/recalculate_occurrence_consensus.rb
#   bin/rails runner script/recalculate_occurrence_consensus.rb --apply
class OccurrenceConsensusRepairer
  USAGE = "Usage: bin/rails runner " \
          "script/recalculate_occurrence_consensus.rb [--apply]"
  PROGRESS_EVERY = 50

  def self.from_argv(argv)
    apply = argv.delete("--apply").present?
    abort("#{USAGE}\nUnrecognized: #{argv.join(" ")}") if argv.any?

    new(apply: apply)
  end

  def initialize(apply:)
    @apply = apply
    @changed = 0
    @started = Time.zone.now
  end

  def run
    puts(@apply ? "APPLYING changes." : "DRY RUN.")
    ids = disagreeing_occurrence_ids
    puts("#{ids.size} Occurrences have Observations that disagree.")
    ids.each_with_index do |id, index|
      repair(Occurrence.find(id))
      progress(index + 1, ids.size)
    end
    summarize(ids.size)
  end

  private

  def disagreeing_occurrence_ids
    Observation.where.not(occurrence_id: nil).group(:occurrence_id).
      having(Observation[:name_id].count(true).gt(1)).
      order(:occurrence_id).pluck(:occurrence_id)
  end

  # Without --apply the recalculation runs inside a transaction that is
  # rolled back, so the report shows what --apply would write.
  def repair(occurrence)
    before = names_by_observation(occurrence)
    Occurrence.transaction do
      occurrence.recalculate_consensus!(email: false)
      report(occurrence, before, names_by_observation(occurrence))
      raise(ActiveRecord::Rollback) unless @apply
    end
  end

  def names_by_observation(occurrence)
    occurrence.observations.reload.includes(:name).
      to_h { |obs| [obs.id, obs.name] }
  end

  def report(occurrence, before, after)
    before.each do |obs_id, old_name|
      new_name = after[obs_id]
      next if old_name == new_name

      @changed += 1
      puts("Occurrence #{occurrence.id} Observation #{obs_id}: " \
           "#{label(old_name)} -> #{label(new_name)}")
    end
  end

  def label(name)
    name ? "#{name.text_name} (#{name.id})" : "none"
  end

  def progress(done, total)
    return unless (done % PROGRESS_EVERY).zero?

    elapsed = (Time.zone.now - @started).round
    warn("#{done}/#{total} Occurrences, #{elapsed}s")
  end

  def summarize(total)
    verb = @apply ? "Changed" : "Would change"
    puts("#{verb} #{@changed} Observations in #{total} Occurrences.")
    return if @apply

    puts("Dry run - nothing written. To apply: bin/rails runner " \
         "script/recalculate_occurrence_consensus.rb --apply")
  end
end

OccurrenceConsensusRepairer.from_argv(ARGV.dup).run
