# frozen_string_literal: true

# Joins a Project's iNat import copies to the foray Observations they
# belong with, for the copies that came in before the import, the photo
# scan and saving notes did it themselves. Dry run by default.
#
#   bin/rails runner script/link_inat_copies.rb PROJECT_ID \
#     [--rescan] [--import] [--apply]
#
# Always: each foray Observation holding a field slip whose notes cite
# an iNat number joins the import copy of that record
# (Inat::CitationLinker). Listed, not changed: copies holding another
# slip, cited numbers of the wrong length, Occurrences that would
# overflow.
#
# --rescan: queues the field slip photo scan for every photo of the
# Project's import copies that are in no Occurrence. A photo naming a
# slip in use joins that slip's Occurrence (see DetectFieldSlipQRJob).
#
# --import: imports the cited records MO holds no copy of, when each is
# a fungus or slime mold seen near the foray Observation's place and
# date (Inat::CitedImport). The dry run asks iNat which would qualify.
class LinkInatCopies
  FLAGS = %w[--rescan --import --apply].freeze
  USAGE = "Usage: bin/rails runner script/link_inat_copies.rb PROJECT_ID " \
          "[--rescan] [--import] [--apply]"
  REVIEW = [:other_slip, :implausible, :occurrence_full].freeze

  def self.parse(argv)
    ids, flags = argv.partition { |arg| arg.match?(/\A\d+\z/) }
    unknown = flags - FLAGS
    abort("Unknown argument(s): #{unknown.join(" ")}\n#{USAGE}") if
      unknown.any?
    abort(USAGE) unless ids.one?

    new(Project.find(ids.first), flags)
  end

  def initialize(project, flags)
    @project = project
    @rescan = flags.include?("--rescan")
    @import = flags.include?("--import")
    @apply = flags.include?("--apply")
    @outcomes = []
    @started = Time.zone.now
  end

  def run
    puts("Project #{@project.id} #{@project.title}")
    link_citations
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
    REVIEW.each { |status| list(status) }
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
    copies = unlinked_copies
    pairs = copies.flat_map { |obs| obs.images.map { |img| [obs, img] } }
    if @apply
      pairs.each do |obs, img|
        DetectFieldSlipQRJob.perform_later(obs.id, img.id)
      end
    end
    verb = @apply ? "Queued" : "Would queue"
    puts("#{verb} #{pairs.size} photo scans for #{copies.size} " \
         "import copies in no Occurrence.")
  end

  def unlinked_copies
    Observation.where(id: @project.observations.select(:id)).
      where.not(reflected_at: nil).where(occurrence_id: nil).
      includes(:images).to_a
  end

  def import_cited
    missing = @outcomes.select { |_, o| o.status == :no_import_copy }.
              group_by(&:first)
    missing.each_with_index do |(native, rows), index|
      progress(index, "cited imports")
      import_for(native, rows.map { |_, o| o.inat_id })
      sleep(1) # iNat asks for no more than one request a second
    end
  end

  def import_for(native, inat_ids)
    importer = Inat::CitedImport.new(native, inat_ids)
    record = @apply ? importer.run : importer.check
    puts("  observation #{native.id} cites #{inat_ids.join(", ")}: " \
         "#{import_result(record, importer.matching)}")
  end

  def import_result(record, matching)
    ids = matching.join(", ").presence || "none"
    return "would import #{ids}" unless @apply
    return "imported none" unless record

    "import #{record.id} brings in #{ids}"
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
         "#{" --rescan" if @rescan}#{" --import" if @import} --apply")
  end
end

LinkInatCopies.parse(ARGV).run if $PROGRAM_NAME == __FILE__
