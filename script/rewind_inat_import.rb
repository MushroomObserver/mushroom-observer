# frozen_string_literal: true

# Undoes one run of an iNaturalist import (#5896): the Observations it
# created, their Images, the Names it created that nothing uses after,
# and the Mushroom Observer URL field it wrote on each iNaturalist
# observation.
#
# The run is the import record's last one, from started_at to
# ended_at; an automatic import reuses its record, so an Observation an
# earlier run made is outside the window and left alone.
#
# An Observation someone has touched since -- a Comment, a Naming or
# Vote added after the run, a Project or Species List, a
# specimen record -- is reported and kept, as is an Image anything but
# this run's Observations uses.
#
# The iNaturalist field goes first, and only when it still points at
# the Observation, so iNaturalist is not left pointing at a page that
# is gone; when iNaturalist refuses, the Observation stays for a
# re-run. Image files stay on the image server, as they do when a user
# deletes an Image; the ids are listed at the end.
#
#   bin/rails runner script/rewind_inat_import.rb 1068
#   bin/rails runner script/rewind_inat_import.rb 1068 --apply

class InatImportRewind
  COMMAND = "bin/rails runner script/rewind_inat_import.rb"
  USAGE = "Usage: #{COMMAND} <inat_import_id> [--apply]".freeze
  PAUSE = 1 # second between iNaturalist requests

  def initialize(argv)
    @apply = argv.include?("--apply")
    args = argv - ["--apply"]
    abort(USAGE) unless args.size == 1 && args.first.match?(/\A\d+\z/)

    @import = InatImport.find_by(id: args.first) ||
              abort("No iNat import #{args.first}.")
    @tally = Hash.new(0)
    @image_ids = []
  end

  def run
    check_import
    describe_import
    @token = token if @apply
    observations.each { |obs| process(obs) }
    names.each { |name| process_name(name) }
    report
  end

  private

  def check_import
    abort("Import #{@import.id} is still running.") if @import.job_pending?
    return if @import.started_at && @import.ended_at

    abort("Import #{@import.id} has no start and end to rewind.")
  end

  def describe_import
    puts("Import #{@import.id}, project #{@import.project_id || "none"}, " \
         "run #{@import.started_at} to #{@import.ended_at}, " \
         "#{@import.imported_count} imported.")
  end

  def window
    @import.started_at..@import.ended_at
  end

  def token
    credential = Inat::ServiceCredential.mint
    abort("No iNaturalist token: #{credential.problem}") unless
      credential.usable?

    credential.api_token
  end

  def importer
    @import.user
  end

  def observations
    Observation.where(inat_import_id: @import.id, created_at: window).
      order(:id).to_a
  end

  # The Names this run made, read before anything is removed.
  def names
    @names ||= Name.where(user: importer, created_at: window).to_a
  end

  def process(obs)
    inat_id = inat_id_for(obs)
    line = "Observation #{obs.id} (#{obs.when}, iNat #{inat_id || "?"})"
    changes = changes_since_import(obs)
    return keep(line, changes) if changes.any?

    images = own_images(obs)
    @tally[:observations] += 1
    puts("#{line}, #{images.size} image(s)")
    remove(obs, inat_id, images) if @apply
  end

  def keep(line, changes)
    @tally[:kept] += 1
    puts("#{line}: kept, changed since import (#{changes.join(", ")})")
  end

  # What a person, not the import, has added since.
  def changes_since_import(obs)
    activity(obs).merge(attachments(obs)).
      select { |_, present| present }.keys
  end

  def activity(obs)
    later = (window.end..)
    { "comments" => obs.comments.exists?,
      "later namings" => obs.namings.where(created_at: later).exists?,
      "later votes" => Vote.where(observation: obs, created_at: later).
                       exists? }
  end

  def attachments(obs)
    { "projects" => obs.project_observations.exists?,
      "species lists" => obs.species_list_observations.exists?,
      "collection numbers" => obs.observation_collection_numbers.exists?,
      "fungarium records" => obs.observation_herbarium_records.exists?,
      "occurrence" => obs.occurrence_id.present? }
  end

  # Images only this Observation uses, made by this run.
  def own_images(obs)
    obs.images.where(user: importer, created_at: window).select do |image|
      ObservationImage.where(image: image).
        where.not(observation: obs).none? &&
        image.project_images.none? && image.glossary_term_images.none?
    end
  end

  def inat_id_for(obs)
    ExternalLink.import.
      find_by(target: obs, external_site: ExternalSite.inaturalist)&.
      external_id
  end

  def remove(obs, inat_id, images)
    clear_mo_url(obs, inat_id) if inat_id
    images.each { |image| remove_image(image) }
    obs.destroy!
    @tally[:removed] += 1
    puts("  removed")
  rescue StandardError => e
    @tally[:failed] += 1
    puts("  failed, kept: #{e.message}")
  end

  def remove_image(image)
    image.log_destroy
    image.destroy!
    @image_ids << image.id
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

  # Checked after the Observations go, since theirs were the uses.
  def process_name(name)
    if name_used?(name)
      return puts("Name #{name.id} #{name.text_name}: in use, kept")
    end

    @tally[:names] += 1
    puts("Name #{name.id} #{name.text_name}")
    name.destroy! if @apply
  end

  def name_used?(name)
    Observation.where(name: name).exists? ||
      Naming.where(name: name).exists? ||
      Name.where(synonym_id: name.synonym_id).where.not(id: name.id).
        where.not(synonym_id: nil).exists? ||
      NameDescription.where(name: name).exists?
  end

  def report
    puts("#{@tally[:observations]} Observation(s) and #{@tally[:names]} " \
         "Name(s) to remove, #{@tally[:kept]} Observation(s) kept.")
    unless @apply
      return puts("Dry run - nothing written. To apply: " \
                  "#{COMMAND} #{@import.id} --apply")
    end

    puts("#{@tally[:removed]} removed, #{@tally[:failed]} failed.")
    puts("Image files to clear from the image server: " \
         "#{@image_ids.join(" ")}")
  end
end

InatImportRewind.new(ARGV).run if $PROGRAM_NAME == __FILE__
