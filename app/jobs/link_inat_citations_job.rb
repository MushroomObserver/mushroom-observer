# frozen_string_literal: true

# Links a foray Observation to the import copies of the iNat records its
# notes cite (see Inat::CitationLinker), and imports the cited records
# MO holds no copy of (see Inat::CitedImport). Queued when an
# Observation's notes or Occurrence change and the notes cite an iNat
# number.
class LinkInatCitationsJob < ApplicationJob
  queue_as :default

  # Two saves in a row would otherwise race to import the same record.
  limits_concurrency(to: 1, key: ->(id) { "inat_citations_#{id}" },
                     duration: 10.minutes)

  def perform(observation_id)
    native = Observation.find_by(id: observation_id)
    return unless native

    linker = Inat::CitationLinker.new(native)
    outcomes = linker.link!
    log(native, outcomes)
    import_missing(native, outcomes)
  end

  private

  def import_missing(native, outcomes)
    missing = outcomes.select { |o| o.status == :no_import_copy }
    return if missing.empty?

    Inat::CitedImport.run(native, missing.map(&:inat_id))
  end

  def log(native, outcomes)
    return if outcomes.empty?

    summary = outcomes.map { |o| "#{o.inat_id} #{o.status}" }.join(", ")
    Rails.logger.info(
      "LinkInatCitationsJob: observation #{native.id}: #{summary}"
    )
  end
end
