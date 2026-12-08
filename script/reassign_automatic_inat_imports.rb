# frozen_string_literal: true

# Moves the records an unattended iNaturalist import created to MO's
# importer account (#5845). A pass used to act as the project's owner,
# so Observations, Images, Namings, Votes and import ExternalLinks that
# MO created on its initiative carry a person who did not run them.
#
# Reads provenance rather than a list of ids: an automatic pass keeps
# one InatImport per project with no inat_username and import_others
# set, so its Observations are the ones to move. Rows already held by
# the importer are left alone, and a Naming whose iNaturalist suggester
# resolved to some other MO user keeps that user.
#
# Also deletes an `inat import` API key left unverified in an account
# the pass borrowed, which the old code created and could not use.
#
#   bin/rails runner script/reassign_automatic_inat_imports.rb
#   bin/rails runner script/reassign_automatic_inat_imports.rb --apply

class AutomaticInatImportReassignment
  COMMAND = "bin/rails runner script/reassign_automatic_inat_imports.rb"
  USAGE = "Usage: #{COMMAND} [--apply]".freeze

  def initialize(argv)
    unknown = argv - ["--apply"]
    abort("Unknown argument(s): #{unknown.join(" ")}\n#{USAGE}") if unknown.any?

    @apply = argv.include?("--apply")
    @counts = Hash.new(0)
  end

  def run
    return abort("No user is logged in as #{login}.") unless importer

    imports = automatic_imports
    puts("#{imports.count} automatic import record(s).")
    imports.each { |import| process(import) }
    delete_stale_keys
    report
  end

  private

  def login = Inat::Constants::IMPORTER_LOGIN

  def importer
    return @importer if defined?(@importer)

    @importer = User.find_by(login: login)
  end

  # One record per project, written by Inat::ImportPass#prepare.
  def automatic_imports
    InatImport.where(inat_username: nil, import_others: true).
      where.not(project_id: nil)
  end

  def process(import)
    movable(import).group_by(&:last).each do |from_id, rows|
      report_group(import, from_id, rows.map(&:first))
    end
  end

  def report_group(import, from_id, obs_ids)
    puts("InatImport #{import.id} (project #{import.project_id}): " \
         "#{obs_ids.size} Observation(s) held by user #{from_id} " \
         "-- #{obs_ids.join(", ")}")
    move(obs_ids, from_id)
  end

  # Held by anyone but the importer. The import's user says nothing
  # about this: the first cycle after the fix deployed moved that to
  # the importer, while the Observations it had created stayed where
  # they were. Reporting the holder found, grouped, is what lets a
  # dry run show an Observation someone has since taken over before
  # an operator moves it.
  def movable(import)
    Observation.where(inat_import_id: import.id).
      where.not(user_id: importer.id).pluck(:id, :user_id)
  end

  def move(obs_ids, from_id)
    image_ids = ObservationImage.where(observation_id: obs_ids).
                pluck(:image_id)
    naming_ids = Naming.where(observation_id: obs_ids, user_id: from_id).
                 pluck(:id)

    reassign(Observation.where(id: obs_ids), :observations)
    reassign(Image.where(id: image_ids, user_id: from_id), :images)
    reassign(Naming.where(id: naming_ids), :namings)
    reassign(Vote.where(naming_id: naming_ids, user_id: from_id), :votes)
    reassign(links_for(obs_ids, image_ids, from_id), :external_links)
  end

  def links_for(obs_ids, image_ids, from_id)
    ExternalLink.where(user_id: from_id).
      where(target_type: "Observation", target_id: obs_ids).
      or(ExternalLink.where(user_id: from_id).
         where(target_type: "Image", target_id: image_ids))
  end

  def reassign(scope, label)
    count = scope.count
    return if count.zero?

    @counts[label] += count
    scope.update_all(user_id: importer.id) if @apply
  end

  # The pass created these and API2 refused every one of them, so an
  # unverified key with these notes is leftover rather than something
  # its account asked for. A verified key is left alone.
  def delete_stale_keys
    stale = APIKey.where(notes: Inat::Constants::MO_API_KEY_NOTES,
                         verified: nil).
            where.not(user_id: importer.id)
    stale.each do |key|
      puts("Unverified #{key.notes.inspect} key #{key.id} " \
           "in user #{key.user_id}'s account")
    end
    count = stale.count
    return if count.zero?

    @counts[:api_keys] += count
    stale.destroy_all if @apply
  end

  def report
    return puts("Nothing to move.") if @counts.empty?

    @counts.each { |label, count| puts("  #{label}: #{count}") }
    return puts("Moved to #{login} (user #{importer.id}).") if @apply

    puts("Dry run - nothing written. To apply: #{COMMAND} --apply")
    puts("Contributions are recomputed by RefreshAllUserStatsJob.")
  end
end

AutomaticInatImportReassignment.new(ARGV).run if $PROGRAM_NAME == __FILE__
