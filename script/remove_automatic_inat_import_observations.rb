# frozen_string_literal: true

# Removes the Observations a project's automatic iNaturalist import
# brought in by mistake, and the Mushroom Observer URL field that
# import wrote on each iNaturalist observation (#5896).
#
# The import dropped the project's start date from its search, so the
# mistake is the Observations dated before it. Those are removed; the
# rest are reported and left alone, since an import can bring in an
# Observation outside its project's other constraints on purpose.
#
# The field is removed first, and only when it still points at this
# Observation, so iNaturalist is not left pointing at a page that is
# gone. When iNaturalist refuses, the Observation stays for a re-run.
#
#   bin/rails runner script/remove_automatic_inat_import_observations.rb 404
#   bin/rails runner script/remove_automatic_inat_import_observations.rb \
#     404 --apply

class AutomaticInatImportRemoval
  COMMAND = "bin/rails runner " \
            "script/remove_automatic_inat_import_observations.rb"
  USAGE = "Usage: #{COMMAND} <project_id> [--apply]".freeze
  PAUSE = 1 # second between iNaturalist requests

  def initialize(argv)
    @apply = argv.include?("--apply")
    args = argv - ["--apply"]
    abort(USAGE) unless args.size == 1 && args.first.match?(/\A\d+\z/)

    @project = Project.find_by(id: args.first) ||
               abort("No project #{args.first}.")
    @found = 0
    @removed = 0
    @kept = 0
    @failed = 0
  end

  def run
    import = InatImport.automatic_for(@project).first
    abort("Project #{@project.id} has no automatic import.") unless import
    abort("Project #{@project.id} has no start date.") unless
      @project.start_date

    @token = token if @apply
    observations(import).each { |obs| process(obs) }
    report
  end

  private

  def token
    credential = Inat::ServiceCredential.mint
    abort("No iNaturalist token: #{credential.problem}") unless
      credential.usable?

    credential.api_token
  end

  def observations(import)
    Observation.where(inat_import_id: import.id).order(:id).to_a
  end

  def process(obs)
    inat_id = inat_id_for(obs)
    line = "Observation #{obs.id} (#{obs.when}, iNat #{inat_id || "?"})"
    return keep(line, "not before the project start") unless early?(obs)

    @found += 1
    puts(line)
    remove(obs, inat_id) if @apply
  end

  def early?(obs)
    obs.when < @project.start_date
  end

  def keep(line, why)
    @kept += 1
    puts("#{line}: #{why}, kept")
  end

  def inat_id_for(obs)
    ExternalLink.import.
      find_by(target: obs, external_site: ExternalSite.inaturalist)&.
      external_id
  end

  def remove(obs, inat_id)
    clear_mo_url(obs, inat_id) if inat_id
    obs.destroy!
    @removed += 1
    puts("  removed")
  rescue StandardError => e
    @failed += 1
    puts("  failed, kept: #{e.message}")
  end

  def clear_mo_url(obs, inat_id)
    field = mo_url_field(inat_id)
    return puts("  no MO URL field on iNat") unless field
    unless field[:value].to_s.match?(%r{/#{obs.id}\z})
      return puts("  iNat MO URL is #{field[:value]}, left alone")
    end

    request(method: :delete,
            path: "observation_field_values/#{field[:uuid] || field[:id]}")
    puts("  MO URL field removed from iNat")
  end

  def mo_url_field(inat_id)
    response = request(path: "observations/#{inat_id}")
    result = JSON.parse(response.body, symbolize_names: true)[:results]&.first
    result&.dig(:ofvs)&.find do |ofv|
      ofv[:field_id] == Inat::Constants::MO_URL_OBSERVATION_FIELD_ID
    end
  rescue RestClient::NotFound
    nil # deleted on iNaturalist, so no field is left to clear
  end

  def request(**)
    sleep(PAUSE)
    Inat::APIRequest.new(@token).request(**)
  end

  def report
    puts("#{@found} to remove, #{@kept} kept as on or after " \
         "#{@project.start_date}.")
    unless @apply
      return puts("Dry run - nothing written. To apply: " \
                  "#{COMMAND} #{@project.id} --apply")
    end

    puts("#{@removed} removed, #{@failed} failed.")
  end
end

AutomaticInatImportRemoval.new(ARGV).run if $PROGRAM_NAME == __FILE__
