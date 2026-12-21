# frozen_string_literal: true

# Joins a Project's iNat import copies to the foray Observations they
# belong with, for the copies that came in before the import, the photo
# scan and saving notes did it themselves. Dry run by default.
#
#   bin/rails runner script/link_inat_copies.rb PROJECT_ID \
#     [--rescan] [--import] [--apply] [LOG_FILE ...]
#
# Always: each foray Observation holding a field slip whose notes cite
# an iNat number joins the import copy of that record
# (Inat::CitationLinker). Listed, not changed: copies holding another
# slip, cited numbers of the wrong length, Occurrences that would
# overflow.
#
# LOG_FILE: production logs, plain or gzipped. Each scan they record as
# refused because its slip was in use joins the slip's Occurrence when
# the Observation is one of this Project's import copies still in no
# Occurrence; the slip code is in the log line, so no photo is read
# again. A refusal for any other Observation is listed for review.
#
# --rescan: queues the photo scan for the import copies in no Occurrence
# that came in before the scan existed, skipping photos that already
# have a slip read. Every later copy was scanned when it arrived.
#
# --import: imports the cited records MO holds no copy of, when each is
# a fungus or slime mold seen near the foray Observation's place and
# date (Inat::CitedImport), in one import per Project. The dry run asks
# iNat which would qualify.
class LinkInatCopies
  FLAGS = %w[--rescan --import --apply].freeze
  USAGE = "Usage: bin/rails runner script/link_inat_copies.rb PROJECT_ID " \
          "[--rescan] [--import] [--apply] [LOG_FILE ...]"
  # When DetectFieldSlipQRJob went into production.
  SCAN_STARTED = Time.zone.parse("2026-08-09")

  def self.parse(argv)
    ids, rest = argv.partition { |arg| arg.match?(/\A\d+\z/) }
    logs, flags = rest.partition { |arg| File.file?(arg) }
    unknown = flags - FLAGS
    abort("Unknown argument(s): #{unknown.join(" ")}\n#{USAGE}") if
      unknown.any?
    abort(USAGE) unless ids.one?

    new(Project.find(ids.first), flags, logs)
  end

  def initialize(project, flags, logs = [])
    @project = project
    @logs = logs
    @rescan = flags.include?("--rescan")
    @import = flags.include?("--import")
    @apply = flags.include?("--apply")
    @outcomes = []
    @started = Time.zone.now
  end

  def run
    puts("Project #{@project.id} #{@project.title}")
    link_citations
    InUseRefusals.new(@project, @logs, apply: @apply).run if @logs.any?
    rescan if @rescan
    import_cited if @import
    finish
  end

  private

  def natives
    Observation.where(id: @project.observations.select(:id)).
      where(reflected_at: nil).
      where(Observation[:notes].matches("%iNat%").
            or(Observation[:notes].matches("%observations/%"))).
      includes(occurrence: :field_slip)
  end

  def link_citations
    natives.each_with_index do |native, index|
      progress(index, "citations")
      linker = Inat::CitationLinker.new(native)
      outcomes = @apply ? linker.link! : linker.plan
      @outcomes.concat(outcomes.map { |o| [native, o] })
    end
    report_citations
  end

  def report_citations
    tally = @outcomes.map { |_, o| o.status }.tally
    puts("Cited iNat numbers: #{tally.sort.to_h}")
    Inat::CitationLinker::REVIEW.each { |status| list(status) }
    list(@apply ? :linked : :linkable)
  end

  def list(status)
    rows = @outcomes.select { |_, o| o.status == status }
    return if rows.empty?

    puts("#{status}:")
    rows.each do |native, o|
      copy = o.reflection_id ? " copy #{o.reflection_id}" : ""
      puts("  observation #{native.id} cites #{o.inat_id}#{copy}")
    end
  end

  def rescan
    copies = unscanned_copies
    pairs = unread_photos(copies)
    if @apply
      pairs.each do |obs, img|
        DetectFieldSlipQRJob.perform_later(obs.id, img.id)
      end
    end
    verb = @apply ? "Queued" : "Would queue"
    puts("#{verb} #{pairs.size} photo scans for #{copies.size} " \
         "import copies from before the scan existed.")
  end

  # A photo with a slip read was a slip photo, and is settled.
  def unread_photos(copies)
    read = FieldSlipExtract.where(status: "complete").pluck(:image_id).to_set
    copies.flat_map do |obs|
      obs.images.reject { |img| read.include?(img.id) }.map { |img| [obs, img] }
    end
  end

  def unscanned_copies
    Observation.where(id: @project.observations.select(:id)).
      where.not(reflected_at: nil).where(occurrence_id: nil).
      where(created_at: ...SCAN_STARTED).includes(:images).to_a
  end

  # One import per Project, so a long list costs a few requests to iNat
  # rather than several for each foray Observation.
  def import_cited
    uncopied_citations.group_by { |native, _| slip_project(native) }.
      each_value { |citations| import_for(citations.to_h) }
  end

  def uncopied_citations
    @outcomes.select { |_, o| o.status == :no_import_copy }.
      group_by(&:first).
      transform_values { |rows| rows.map { |_, o| o.inat_id } }
  end

  def slip_project(native) = native.occurrence&.field_slip&.project

  def import_for(citations)
    importer = Inat::CitedImport.new(citations)
    record = @apply ? importer.run : importer.check
    citations.each do |native, inat_ids|
      ids = importer.matching_for(native).join(", ").presence || "none"
      puts("  observation #{native.id} cites #{inat_ids.join(", ")}: " \
           "#{@apply ? "imported" : "would import"} #{ids}" \
           "#{turned_away(importer.rejections_for(native))}")
    end
    puts(import_summary(record, importer.matching))
  end

  def turned_away(rejections)
    return "" if rejections.empty?

    reasons = rejections.map { |id, why| "#{id} (#{why.to_s.tr("_", " ")})" }
    "; turned away #{reasons.join(", ")}"
  end

  def import_summary(record, matching)
    return "Would import #{matching.size} records in one import." unless @apply
    return "Imported none." unless record

    "Import #{record.id} brings in #{matching.size} records."
  end

  def progress(index, what)
    return unless index.positive? && (index % 100).zero?

    warn("#{what}: #{index} observations, " \
         "#{(Time.zone.now - @started).round}s")
  end

  def finish
    return if @apply

    puts("Dry run - nothing written. To apply: bin/rails runner " \
         "script/link_inat_copies.rb #{@project.id}" \
         "#{" --rescan" if @rescan}#{" --import" if @import} --apply" \
         "#{@logs.map { |log| " #{log}" }.join}")
  end

  # The scans production logs record as refused because the slip was
  # already on an Occurrence.
  class InUseRefusals
    LINE = /
      (?:DetectFieldSlipQRJob|ResolveFieldSlipCodeJob|ExtractFieldSlipJob):
      \s(?:read\scode\s)?(\S+)\s->\sin_use
      \s\(observation\s(\d+),\simage\s(\d+)\)
    /x

    def initialize(project, logs, apply:)
      @project = project
      @logs = logs
      @apply = apply
    end

    def run
      refusals = read_logs
      puts("In-use refusals in the logs for this Project: #{refusals.size}")
      refusals.each do |code, obs|
        result = outcome(code, obs)
        report(code, obs, result)
        record(code, obs, result) if @apply
      end
    end

    private

    # Each distinct Observation and code, for this Project's Observations.
    # A copy refused two different slips gets the first joined and the
    # second listed as already in an Occurrence.
    def read_logs
      found = logged_refusals
      members = @project.observations.where(id: found.map(&:first)).
                index_by(&:id)
      found.filter_map { |id, code| [code, members[id]] if members[id] }
    end

    def logged_refusals
      found = Set.new
      @logs.each do |path|
        each_line(path) do |line|
          match = LINE.match(line) or next
          found << [match[2].to_i, match[1]]
        end
      end
      found
    end

    def each_line(path, &block)
      if path.end_with?(".gz")
        Zlib::GzipReader.open(path) { |gz| gz.each_line(&block) }
      else
        File.foreach(path, &block)
      end
    end

    def outcome(code, obs)
      occurrence = FieldSlip.find_by(code: code)&.occurrence
      blocker = blocker(obs, occurrence)
      return blocker if blocker
      return :would_join unless @apply

      FieldSlip::Attacher.attach(observation: obs, code: code, user: obs.user,
                                 join_in_use: true)
    end

    def blocker(obs, occurrence)
      if obs.occurrence_id
        same = occurrence&.id == obs.occurrence_id
        return same ? :settled : :already_in_an_occurrence
      end
      return :not_an_import_copy unless obs.reflection?

      :slip_has_no_occurrence unless occurrence
    end

    # What is left goes on the Project's Slip Review page. A refusal for
    # an Observation that is not an import copy is the in-use refusal
    # the scan logged.
    def record(code, obs, result)
      result = :in_use if result == :not_an_import_copy
      FieldSlipReviewItem.record_scan!(observation: obs, image: nil,
                                       code: code, result: result)
    end

    def report(code, obs, outcome)
      return if outcome == :settled

      puts("  observation #{obs.id} #{code}: #{outcome}")
    end
  end
end

LinkInatCopies.parse(ARGV).run if $PROGRAM_NAME == __FILE__
