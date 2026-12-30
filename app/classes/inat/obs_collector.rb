# frozen_string_literal: true

# Who an iNat observation says collected it: the value of the first
# collector observation field present, else the iNat login.
class Inat::ObsCollector
  FIELDS = [
    "Collector's name", # 2025 Continental MycoBlitz
    "Collector’s Name", # right single quote
    "Collector Names",
    "Names of Collectors",
    "Collector's Full Name",
    "Collector",
    "Name of collector",
    "Original Collector/Observer",
    "Collector name",
    "Collectors Name",
    "Original Collector/ Observer"
  ].freeze

  # The Observation collector attributes for an iNat observation, with
  # the source the collected Participant link records.
  def self.attributes(inat_obs, owner:)
    Observation.resolve_collector(inat_obs.collector, owner:,
                                                      match_inat: true).
      merge(collector_source: inat_obs.collector_source)
  end

  def initialize(inat_obs)
    @inat_obs = inat_obs
  end

  def text
    field ? field[:value] : @inat_obs[:user][:login]
  end

  def source
    field ? :inat_field : :inat_login
  end

  private

  def field
    @field ||= FIELDS.lazy.map { |name| @inat_obs.inat_obs_field(name) }.
               find(&:present?)
  end
end
