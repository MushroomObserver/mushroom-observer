# frozen_string_literal: true

#  = Checklist
#
#  This class calculates a checklist of species observed by users,
#  projects, etc.
#
#  == Methods
#
#  num_genera::      Number of genera seen.
#  num_species::     Number of species seen.
#  num_taxa::        Number of distinct taxa.
#  genera::          List of genera (text_name) seen.
#  species::         List of species (text_name) seen.
#  taxa::            List of taxa seen.
#
#  == Usage
#
#    data = Checklist::ForUser.new(user)
#    puts "Life List: #{data.num_species} species in #{data.num_genera} genera."
#
################################################################################

class Checklist
  # Build list of species observed by entire site.
  class ForSite < Checklist
    def initialize
      @observations = Observation.all
    end
  end

  # Build list of species observed by one User.
  class ForUser < Checklist
    def initialize(user)
      @user = user
      @observations = user.observations
    end

    private

    def name_query_params
      { observation_query: { by_users: @user } }
    end
  end

  # Build list of species observed by one Project.
  class ForProject < Checklist
    def initialize(project, location = nil,
                   include_sub_locations: false)
      @project = project
      @location = location
      @include_sub_locations = include_sub_locations
      base = project.visible_observations
      @observations =
        if location.present? && include_sub_locations
          sub_location_observations(base, location)
        elsif location.present?
          base.within_locations([location])
        else
          base
        end
    end

    def sub_location_observations(base, location)
      escaped = ActiveRecord::Base.sanitize_sql_like(
        location.name
      )
      tbl = Location.arel_table
      base.joins(:location).where(
        tbl[:name].matches("%, #{escaped}").
          or(tbl[:name].eq(location.name))
      )
    end

    # Not delegated to `@project.target_name_ids` -- same staleness
    # risk as `target_names` above.
    def target_name_ids
      target_names.map(&:id)
    end

    # Number of target names attached to the project.
    def num_targets
      target_names.size
    end

    # Number of target names with at least one observation whose
    # consensus name is the target name itself. Observations using a
    # synonym do not count — see issue #4152. The goal is to encourage
    # admins and members to re-identify obs to match the project's
    # target names rather than letting synonyms silently satisfy them.
    def num_targets_observed
      directly_observed_target_name_ids.size
    end

    def num_targets_unobserved
      num_targets - num_targets_observed
    end

    # Target name tuples without a direct observation in the project.
    # Includes targets whose synonym was observed — those are surfaced
    # with the `+` marker via duplicate_synonyms (see #4152).
    def unobserved_target_taxa
      calc_checklist unless defined?(@unobserved_target_taxa)
      @unobserved_target_taxa
    end

    private

    def name_query_params
      { observation_query: project_observation_query_params }
    end

    def project_observation_query_params
      params = { projects: @project }
      return params if @location.blank?

      if @include_sub_locations
        params.merge(
          locations: { lookup: @location, include_sub_locations: true }
        )
      else
        params.merge(within_locations: @location)
      end
    end

    def calc_checklist
      super
      compute_unobserved_target_taxa
      # @duplicate_synonyms and @any_deprecated are set by `super` from
      # the observation-query results only. Recompute them across the
      # full rendered set (observed + unobserved targets) so the `+`
      # marker fires for synonym-pairs that span observed and unobserved
      # panels, and the `*` footnote legend appears when the only
      # deprecated name on the page is an unobserved target.
      recompute_rendered_taxa_flags
    end

    # Tuple shape is [text_name, id, deprecated, synonym_id, rank]
    # (see calc_taxa and target_tuple).
    def recompute_rendered_taxa_flags
      tuples = taxa + unobserved_target_taxa
      synonym_ids = tuples.filter_map { |tuple| tuple[3] }
      @duplicate_synonyms =
        synonym_ids.tally.select { |_id, count| count > 1 }.keys
      @any_deprecated = tuples.any? { |tuple| tuple[2] }
    end

    def calc_counts
      super
      merge_target_names_into_counts
    end

    # Queried directly via ProjectTargetName, not `@project.target_names`
    # -- that association is eager-loaded (strict_loading) at the start
    # of nearly every request, so it's stale by the time an action adds
    # or removes a target name earlier in the same request (#5629).
    def target_names
      @target_names ||= Name.where(
        id: ProjectTargetName.where(project_id: @project.id).select(:name_id)
      ).to_a
    end

    # Target name ids whose own name appears as the consensus name of
    # at least one observation in the project. Synonym observations do
    # not count — see issue #4152.
    def directly_observed_target_name_ids
      @directly_observed_target_name_ids ||=
        compute_directly_observed_target_name_ids
    end

    def compute_directly_observed_target_name_ids
      return Set.new if target_names.empty?

      obs_name_ids = @observations.distinct.pluck(:name_id).to_set
      return Set.new if obs_name_ids.empty?

      target_names.filter_map do |name|
        name.id if obs_name_ids.include?(name.id)
      end.to_set
    end

    def compute_unobserved_target_taxa
      observed = directly_observed_target_name_ids
      @unobserved_target_taxa =
        target_names.
        reject { |name| observed.include?(name.id) }.
        sort_by(&:text_name).
        map { |name| target_tuple(name) }
    end

    def target_tuple(name)
      [name.text_name, name.id, name.deprecated, name.synonym_id, name.rank,
       name.display_name_without_authors]
    end

    # Each row shows its own direct observation count (exact-name
    # match, inherited from Checklist#calc_counts). Unobserved
    # targets default to 0 so the "(0)" placeholder renders. The
    # rollup logic lives on the Update-tab side (candidate_name_ids)
    # so admins can see which obs are using an old/synonym name and
    # decide whether to re-identify them.
    def merge_target_names_into_counts
      target_names.each do |name|
        @counts[name.text_name] ||= 0
      end
    end
  end

  # Build list of species observed by one SpeciesList.
  class ForSpeciesList < Checklist
    def initialize(list)
      @list = list
      @observations = list.observations
    end

    private

    def name_query_params
      { observation_query: { species_lists: @list } }
    end
  end

  ##############################################################################

  def num_genera
    calc_checklist unless @genera
    @genera.length
  end

  def num_species
    calc_checklist unless @species
    @species.length
  end

  def num_taxa
    calc_checklist unless @taxa
    @taxa.length
  end

  # Taxa observed at rank <= Species (Form, Variety, Subspecies, Species).
  def species_level_observed_taxa
    taxa.select { |tuple| species_level_rank?(tuple[4]) }
  end

  # Taxa observed at rank > Species (Genus, infrageneric ranks, Group, ...).
  def higher_level_observed_taxa
    taxa.reject { |tuple| species_level_rank?(tuple[4]) }
  end

  # Distinct synonym groups among observed species-level taxa.
  # Names sharing a synonym_id collapse to one group; records with no
  # synonym_id are each their own group.
  def num_species_observed
    distinct_synonym_group_count(species_level_observed_taxa)
  end

  def num_higher_level_observed
    distinct_synonym_group_count(higher_level_observed_taxa)
  end

  def genera
    calc_checklist unless @genera
    @genera.values.sort
  end

  def species
    calc_checklist unless @species
    @species.values.sort
  end

  def taxa
    calc_checklist unless @taxa
    @taxa
  end

  def duplicate_synonyms
    calc_checklist unless @duplicate_synonyms
    @duplicate_synonyms
  end

  def any_deprecated?
    calc_checklist unless @any_deprecated
    @any_deprecated
  end

  def counts
    calc_counts unless @counts
    @counts
  end

  # Taxa in this checklist whose name does not appear in `other`
  # (compared by name id). Used for the "Missing Taxa" panel on a
  # species-list checklist with project context.
  def taxa_not_in(other)
    other_ids = other.taxa.to_set { |tuple| tuple[1] }
    taxa.reject { |tuple| other_ids.include?(tuple[1]) }
  end

  private

  def calc_checklist
    # @taxa is normalized to an Array of tuples so callers like
    # species_level_observed_taxa can always iterate safely. @genera
    # and @species remain Hashes because downstream code calls
    # .values.sort on them.
    @taxa = []
    @genera = {}
    @species = {}
    @annotations = {}
    @duplicate_synonyms = []
    @any_deprecated = false
    count_taxa_genera_and_species(resolve_misspellings(query.results))
  end

  # Swaps each misspelled Name for its correct spelling, deduping
  # against any correct-spelling row already present. Fetches the
  # correct Name itself when no observation in scope used it directly.
  def resolve_misspellings(results)
    misspelled, correct = results.partition(&:is_misspelling?)
    return correct if misspelled.empty?

    missing_ids = misspelled.map(&:correct_spelling_id).uniq -
                  correct.map(&:id)
    extra = missing_ids.empty? ? [] : Name.where(id: missing_ids).to_a
    (correct + extra).uniq(&:id)
  end

  # These can't be hashes since they get sorted
  def count_taxa_genera_and_species(results)
    return if results.empty?

    @taxa = calc_taxa(results).sort
    @duplicate_synonyms = calc_duplicate_synonyms(results)
    @any_deprecated = results.any? { |result| result[:deprecated] }

    relevant_ranks = Name.genus_display_ranks
    g_results = results.select do |result|
      rank = Name.ranks[result[:rank]]
      relevant_ranks.include?(rank)
    end

    s_results = results.select do |result|
      Name.ranks[result[:rank]] <= Name.ranks[:Species]
    end

    # This could include groups etc, so we just want to store the genus names.
    # Doubles and parent/children will just overwrite each other, no IDs stored.
    @genera = g_results.to_h do |result|
      genus_name = result[:text_name].split(" ", 2)[0]
      [genus_name, genus_name]
    end

    s_results.each do |result|
      gn, sp, pr = result[:text_name].split(" ", 3)
      @genera[gn] = gn
      sp = "#{sp} #{pr}" if sp == "sp." && pr
      @species[[gn, sp]] = ["#{gn} #{sp}", result[:id]]
    end
  end

  def calc_taxa(results)
    results.to_h do |result|
      [result[:text_name],
       [result[:text_name], result[:id],
        result[:deprecated], result[:synonym_id], result[:rank],
        result.display_name_without_authors]]
    end.values
  end

  def calc_duplicate_synonyms(results)
    values = results.pluck(:synonym_id)
    values.tally.select { |value, count| value.present? && count > 1 }.keys
  end

  def calc_counts
    calc_checklist unless @taxa
    raw_counts = @observations.joins(:name).group(:name_id).count
    @counts = merge_misspelling_counts(raw_counts)
  end

  # Redirects each misspelled Name's count onto its correct spelling's
  # text_name, matching the row resolve_misspellings leaves in @taxa.
  def merge_misspelling_counts(name_id_counts)
    correct_spelling_by_id = Name.where(id: name_id_counts.keys).
                             where.not(correct_spelling_id: nil).
                             pluck(:id, :correct_spelling_id).to_h
    resolved_ids = name_id_counts.keys.map do |id|
      correct_spelling_by_id[id] || id
    end
    text_name_by_id = Name.where(id: resolved_ids.uniq).pluck(:id,
                                                              :text_name).to_h

    counts = Hash.new(0)
    name_id_counts.each do |id, count|
      resolved_id = correct_spelling_by_id[id] || id
      counts[text_name_by_id[resolved_id]] += count
    end
    counts
  end

  def species_level_rank?(rank)
    return false if rank.blank?

    Name.ranks[rank.to_s] <= Name.ranks[:Species]
  end

  def distinct_synonym_group_count(tuples)
    tuples.map { |tuple| tuple[3] || "id:#{tuple[1]}" }.uniq.size
  end

  # Query-backed so taxa come back sorted and distinct via SQL, not
  # Ruby. `misspellings: :include` surfaces misspelled Names so
  # resolve_misspellings (calc_checklist) can redirect them to their
  # correct spelling -- Query excludes them by default.
  def query(_args = {})
    Query.create_query(:Name, **name_query_params, misspellings: :include)
  end

  # Site-wide: every name with at least one observation, no subquery.
  # Subclasses override this with an observation_query scoped to the
  # user/project/species_list.
  def name_query_params
    { has_observations: true }
  end
end
