# frozen_string_literal: true

class Inat
  # How many iNat observations a project's saved configuration would
  # bring in (#5416), counted without importing anything.
  #
  # One number, for the configuration as stored: the sister project
  # narrowed by the project's constraints when it follows them, or
  # whichever of the two is set. It excludes what MO already holds,
  # using the same "Mushroom Observer URL" field filter the importer
  # uses, so the number is what is left to import rather than what
  # exists.
  #
  # A configuration that sets neither shape has no number, since the
  # search would be every fungus on iNat; the page says so instead.
  #
  # A page reads the number stored on the row rather than asking iNat,
  # so nobody waits on another site to read a page. `ask` is what
  # queries iNat and stores what it answers; InatCandidateCountJob is
  # what calls it.
  class CandidateCount
    include Inat::Constants
    include Inat::JsonFetch

    # total is nil when nothing is stored yet or iNat could not answer,
    # so the page shows nothing rather than a wrong number. checked_at
    # is when iNat answered it, which the page shows beside it.
    #
    # The unresolved lists are targets iNat does not know, left out of
    # the search rather than guessed at: that is why a count can be
    # bigger than the project means. looked_up of targets have a saved
    # lookup; until all do there is no total, since it would count a
    # narrower search.
    Candidates = Data.define(:configured, :total, :checked_at,
                             :unresolved_names, :unresolved_locations,
                             :looked_up, :targets) do
      def incomplete?
        looked_up < targets
      end
    end

    # What a page shows: the stored number and its date. No network.
    def self.for(project_site:)
      new(project_site).candidates
    end

    # Asks iNat and stores what it answers, returning the same shape
    # `for` gives.
    def self.ask(project_site:)
      new(project_site).refresh
    end

    # Asks iNat and stores what it answers, returning the number iNat
    # gave this time, or nil when it gave none. What gates an import
    # reads this, since a refusal leaves the last stored number in
    # place.
    def self.answer(project_site:)
      new(project_site).answer
    end

    def initialize(project_site)
      @project_site = project_site
      @search = Inat::ProjectSearch.new(project_site)
      @mapper = @search.mapper
    end

    def candidates
      return unconfigured unless @project_site.configured?

      # The mapper fills its unresolved lists while the search is
      # built, so the search is built before they are read.
      search_params
      Candidates.new(configured: true, total: stored_total,
                     checked_at: @project_site.candidate_count_checked_at,
                     unresolved_names: @mapper.unresolved_names,
                     unresolved_locations: @mapper.unresolved_locations,
                     looked_up: @search.targets_looked_up,
                     targets: @search.targets_to_look_up)
    end

    def refresh
      answer
      candidates
    end

    def answer
      return nil unless @project_site.configured?

      total = count
      store(total)
      total
    end

    private

    def unconfigured
      Candidates.new(configured: false, total: nil, checked_at: nil,
                     unresolved_names: [], unresolved_locations: [],
                     looked_up: 0, targets: 0)
    end

    def search_params = @search_params ||= @search.params

    # A number the page should not show yet: a search missing a target
    # lookup counts something narrower than the project means.
    def stored_total
      return nil unless @search.complete?

      @project_site.candidate_count
    end

    # A refusal leaves the stored number and its date alone, so the
    # page keeps saying when the number it shows was answered. Zero is
    # an answer, not a refusal.
    def store(total)
      return if total.nil? || !@project_site.persisted?

      @project_site.record_candidate_count(total)
    end

    def count
      return nil unless @search.complete?

      query = search_params.merge(BASE_FILTER_PARAMS).
              merge(only_id: true, per_page: 1).to_query
      fetch_json("observations?#{query}")&.dig("total_results")
    end
  end
end
