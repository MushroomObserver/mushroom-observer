# frozen_string_literal: true

class Inat
  # The iNat observation search one project's configuration describes
  # (#5416): its sister collection there, narrowed by whichever of the
  # project's constraints it follows.
  #
  # The candidate count on the External Sites tab and the import a
  # project admin starts both read this, so the number an admin is
  # shown and the observations an import brings in answer one question.
  class ProjectSearch
    include Inat::Constants

    attr_reader :mapper

    def initialize(project_site)
      @project_site = project_site
      @mapper = Inat::ConstraintMapper.new(project_site.project)
    end

    def params
      params = {}
      params.merge!(@mapper.params)
      if @project_site.remote_project_id.present?
        params[:project_id] = @project_site.remote_project_id
      end
      # Whatever else is set, MO imports fungi and slime moulds.
      params[:taxon_id] ||= IMPORTABLE_TAXON_IDS_ARG
      params
    end

    # The search as a page a person can open, which is also the form an
    # import takes it in.
    #
    # An observation search carrying the numeric project id, not
    # `ProjectExternalSite#remote_url`: a `/projects/<id>` or
    # `/projects/<slug>` address is the sister project's page rather
    # than a search, and `Inat::URLNormalizer` accepts only
    # `/observations`. The id is what MO stores, whatever shape the
    # admin typed (`Inat::ProjectLookup`).
    def url
      "#{SITE}/observations?#{params.to_query}"
    end

    # Convert iNat API URL to iNat website URL. The website requires
    # taxon_ids rather than taxon_id and the website hides unverifiable
    # observations by default.
    def web_url
      args = params.merge(BASE_FILTER_PARAMS, verifiable: "any")
      args[:taxon_ids] = args.delete(:taxon_id)
      "#{SITE}/observations?#{args.to_query}"
    end

    # Target names iNat does not know are left out of the search rather
    # than guessed at, so a project none of whose names resolve searches
    # for every fungus in its area and dates. That is a count worth
    # reading and an import worth refusing, which is why this is asked
    # separately from the params.
    def targets_resolved?
      return true unless @project_site.project.target_names_present?

      @mapper.target_taxon_ids.any?
    end

    # False when a target the search follows has no saved lookup, so
    # the search would cover only part of what the project targets.
    def complete?
      targets_looked_up == targets_to_look_up
    end

    # The targets this search follows, which are none when it does not
    # follow the project's constraints.
    def targets_to_look_up
      @mapper.target_count
    end

    def targets_looked_up
      @mapper.looked_up_count
    end

    def unresolved_names
      # Resolve first: the mapper fills @unresolved_names as a side
      # effect of target_taxon_ids, and reads empty until it runs.
      @mapper.target_taxon_ids
      @mapper.unresolved_names
    end
  end
end
