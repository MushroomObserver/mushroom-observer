# frozen_string_literal: true

# Finds Observations an unattended iNaturalist import brought in but did
# not standardize, and standardizes them (#5850).
#
# `Inat::ObservationImporter::Standardization#standardize_for_project`
# logs a failure and lets the import stand, so a raise inside
# `Inat::ProjectSlipStandardizer#standardize` leaves an Observation on
# MO that is not a member of the project that imported it and carries
# no field slip link. One such raise reached #alerts on 2026-12-08:
# `with_lock` refuses a record carrying unsaved changes.
#
# Membership is the marker, since `ensure_member` is the last thing
# standardization does. An Observation the project recorded as a
# constraint violation is left alone: that one is deliberately not a
# member.
#
# Voucher numbers come from the iNaturalist observation's fields, which
# this reads nothing from, so a repair matches a native partner by the
# iNat id in its notes and not by voucher number. Anything the voucher
# route would have found is reported rather than linked.
#
#   bin/rails runner script/restandardize_automatic_inat_imports.rb
#   bin/rails runner script/restandardize_automatic_inat_imports.rb --apply

class AutomaticInatImportRestandardization
  COMMAND = "bin/rails runner " \
            "script/restandardize_automatic_inat_imports.rb"
  USAGE = "Usage: #{COMMAND} [--apply]".freeze

  def initialize(argv)
    unknown = argv - ["--apply"]
    abort("Unknown argument(s): #{unknown.join(" ")}\n#{USAGE}") if unknown.any?

    @apply = argv.include?("--apply")
    @found = 0
    @repaired = 0
    @failed = 0
  end

  def run
    automatic_imports.each { |import| process(import) }
    report
  end

  private

  # One record per project, written by Inat::ImportPass#prepare.
  def automatic_imports
    InatImport.where(inat_username: nil, import_others: true).
      where.not(project_id: nil).includes(:project)
  end

  def process(import)
    project = import.project
    return unless project

    unstandardized(import, project).each do |obs|
      @found += 1
      inat_id = inat_id_for(obs)
      puts("Observation #{obs.id} (iNat #{inat_id || "unknown"}) " \
           "is not a member of project #{project.id}")
      repair(import, obs, inat_id) if @apply
    end
  end

  def unstandardized(import, project)
    violations = import.constraint_violation_obs_ids.to_a.map(&:to_i)
    Observation.where(inat_import_id: import.id).
      where.not(id: project.observations.select(:id)).
      where.not(id: violations.presence || [0])
  end

  def inat_id_for(obs)
    ExternalLink.import.
      find_by(target: obs, external_site: ExternalSite.inaturalist)&.
      external_id
  end

  def repair(import, obs, inat_id)
    return puts("  no import link, skipped") if inat_id.blank?

    Inat::ProjectSlipStandardizer.new(import).
      standardize(obs, inat_id: inat_id, vouchers: [])
    @repaired += 1
    puts("  standardized")
  rescue StandardError => e
    @failed += 1
    puts("  failed: #{e.message}")
  end

  def report
    return puts("Every automatic import's Observations are members.") if
      @found.zero?

    puts("#{@found} Observation(s) found.")
    return dry_run_notice unless @apply

    puts("#{@repaired} standardized, #{@failed} still failing.")
  end

  def dry_run_notice
    puts("Dry run - nothing written. To apply: #{COMMAND} --apply")
  end
end

AutomaticInatImportRestandardization.new(ARGV).run if
  $PROGRAM_NAME == __FILE__
