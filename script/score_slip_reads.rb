# frozen_string_literal: true

# Ranks a Project's unreviewed field slip reads by FieldSlip::ReadScore
# into a CSV (default projects/slip_scores/PROJECT_ID.csv) for tuning
# the score. --apply settles the reads that need no person (see
# FieldSlip::ReadScore#settle!), so the Slip Review tab lists only the rest.
#
#   bin/rails runner script/score_slip_reads.rb PROJECT_ID [--apply] \
#     [--csv PATH]
require("csv")

class ScoreSlipReads
  USAGE = "Usage: bin/rails runner script/score_slip_reads.rb PROJECT_ID " \
          "[--apply] [--csv PATH]"
  HEADER = %w[score extract_id observation_id template differences].freeze
  PROGRESS_EVERY = 500

  def self.parse(argv)
    args = argv.dup
    csv = csv_path(args)
    apply = args.delete("--apply").present?
    abort(USAGE) unless args.one? && args.first.match?(/\A\d+\z/)

    new(Project.find(args.first), apply: apply, csv: csv)
  end

  # Takes "--csv PATH" out of args; a missing PATH, or a flag in its
  # place, aborts rather than quietly dropping the flag.
  def self.csv_path(args)
    index = args.index("--csv")
    return unless index

    path = args[index + 1]
    abort(USAGE) if path.nil? || path.start_with?("--")
    args.slice!(index, 2)
    path
  end

  def initialize(project, apply: false, csv: nil)
    @project = project
    @copies = FieldSlip::ProjectInatCopies.new(project)
    @apply = apply
    @csv = csv || Rails.root.join("projects/slip_scores/#{project.id}.csv").
           to_s
    @started = Time.zone.now
  end

  def run
    puts("Project #{@project.id} #{@project.title}")
    scores = score_all
    write_csv(scores)
    summarize(scores)
    mark_matches(scores)
    finish(scores)
  end

  private

  def reads
    FieldSlipExtract.complete.unreviewed.
      where(image_id: ObservationImage.
                      where(observation_id: @project.observations.select(:id)).
                      select(:image_id)).
      includes(image: :observations)
  end

  def score_all
    scores = []
    reads.find_each.with_index do |extract, index|
      progress(index)
      next unless extract.observation

      score = FieldSlip::ReadScore.new(extract, copies: @copies)
      score.score # scored here, so the progress lines count the scoring
      scores << score
    end
    scores.sort_by { |score| -score.score }
  end

  def progress(index)
    return unless index.positive? && (index % PROGRESS_EVERY).zero?

    elapsed = (Time.zone.now - @started).round
    warn("  #{index} reads scored, #{elapsed}s")
  end

  def write_csv(scores)
    FileUtils.mkdir_p(File.dirname(@csv))
    CSV.open(@csv, "w") do |csv|
      csv << HEADER
      scores.each { |score| csv << row(score) }
    end
    puts("Wrote #{scores.size} reads to #{@csv}")
  end

  def row(score)
    extract = score.extract
    [format_points(score.score), extract.id, extract.observation.id,
     extract.template.class.name.demodulize,
     score.differences.map { |diff| describe(diff) }.join(" | ")]
  end

  def describe(diff)
    "#{diff.field} #{diff.kind} #{format_points(diff.points)}: " \
      "#{diff.read.to_s.squish} <- #{diff.current.to_s.squish}"
  end

  def format_points(points) = points.round(1).to_s.delete_suffix(".0")

  def summarize(scores)
    puts("Matching: #{scores.count(&:matches?)} of #{scores.size}")
    puts("Settle without a person: #{scores.count(&:settles_itself?)}")
    kind_counts(scores).each do |(field, kind), count|
      puts("  #{field} #{kind}: #{count}")
    end
  end

  def kind_counts(scores)
    scores.flat_map(&:differences).
      group_by { |diff| [diff.field.to_s, diff.kind.to_s] }.
      transform_values(&:size).sort
  end

  def mark_matches(scores)
    return unless @apply

    scores.select(&:settles_itself?).each(&:settle!)
  end

  def finish(scores)
    count = scores.count(&:settles_itself?)
    if @apply
      puts("Settled #{count} reads.")
    else
      puts("Dry run - nothing written. To settle #{count} reads: " \
           "bin/rails runner script/score_slip_reads.rb " \
           "#{@project.id} --apply")
    end
  end
end

ScoreSlipReads.parse(ARGV).run if $PROGRAM_NAME == __FILE__
