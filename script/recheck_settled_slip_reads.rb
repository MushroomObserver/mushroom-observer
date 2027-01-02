# frozen_string_literal: true

# Returns to a Project's Slip Review list the field slip reads settled
# under earlier rules that the current ones would keep there. A read
# settled with no reviewer goes back when FieldSlip::ReadScore would no
# longer settle it. A read a person saved goes back when its iNat
# number fails a FieldSlip::ReadChecks check and the Observation now
# holds that number, since the reviewer may have saved a misread. Dry
# run by default; lists each read it would return.
#
#   bin/rails runner script/recheck_settled_slip_reads.rb PROJECT_ID \
#     [--apply]
class RecheckSettledSlipReads
  COMMAND = "bin/rails runner script/recheck_settled_slip_reads.rb"
  USAGE = "Usage: #{COMMAND} PROJECT_ID [--apply]".freeze
  PROGRESS_EVERY = 500

  def self.parse(argv)
    args = argv.dup
    apply = args.delete("--apply").present?
    abort(USAGE) unless args.one? && args.first.match?(/\A\d+\z/)

    new(Project.find(args.first), apply: apply)
  end

  def initialize(project, apply: false)
    @project = project
    @apply = apply
    @copies = FieldSlip::ProjectInatCopies.new(project)
    @started = Time.zone.now
  end

  def run
    puts("Project #{@project.id} #{@project.title}")
    returning = find_returning
    returning.each { |extract, reason| report(extract, reason) }
    return_to_list(returning.map(&:first))
    finish(returning.size)
  end

  private

  def reads
    FieldSlipExtract.complete.where.not(reviewed_at: nil).
      where(image_id: ObservationImage.
                      where(observation_id: @project.observations.select(:id)).
                      select(:image_id)).
      includes(image: :observations)
  end

  def find_returning
    found = []
    reads.find_each.with_index do |extract, index|
      progress(index)
      next unless extract.observation

      reason = reason_to_return(extract)
      found << [extract, reason] if reason
    end
    found
  end

  def reason_to_return(extract)
    score = FieldSlip::ReadScore.new(extract, copies: @copies)
    if extract.reviewed_by_id.nil?
      settled_reason(score)
    elsif saved_inat_problem?(score.checks, extract.observation)
      "saved iNat number #{score.checks.inat_number} " \
        "#{kinds(score.checks.problems)}"
    end
  end

  def settled_reason(score)
    return nil if score.settles_itself?

    reasons = unsettled_reasons(score).uniq.join(", ").presence || "other"
    "settled with no reviewer: #{reasons}"
  end

  def unsettled_reasons(score)
    score.checks.problems.map { |problem| problem.kind.to_s } +
      score.unusable_fields.map { |field| "#{field} unusable" } +
      score.differences.reject { |diff| diff.kind == :format }.
      map { |diff| "#{diff.field} #{diff.kind}" }
  end

  def saved_inat_problem?(checks, observation)
    number = checks.inat_number
    number && checks.problems.any? { |problem| inat?(problem) } &&
      observation.notes.to_h.values.join(" ").include?(number)
  end

  def inat?(problem) = problem.kind.to_s.start_with?("inat_")

  def kinds(problems) = problems.map { |problem| problem.kind.to_s }.join(", ")

  def report(extract, reason)
    puts("  image #{extract.image_id} observation " \
         "#{extract.observation.id}: #{reason}")
  end

  def progress(index)
    return unless index.positive? && (index % PROGRESS_EVERY).zero?

    elapsed = (Time.zone.now - @started).round
    warn("  #{index} reads checked, #{elapsed}s")
  end

  def return_to_list(extracts)
    return unless @apply

    FieldSlipExtract.where(id: extracts.map(&:id)).
      update_all(reviewed_at: nil, reviewed_by_id: nil)
  end

  def finish(count)
    if @apply
      puts("Returned #{count} reads to the Slip Review list.")
    else
      puts("Dry run - nothing written. To return #{count} reads: " \
           "#{COMMAND} #{@project.id} --apply")
    end
  end
end

RecheckSettledSlipReads.parse(ARGV).run if $PROGRAM_NAME == __FILE__
