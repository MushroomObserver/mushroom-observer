# frozen_string_literal: true

class Inat
  # builds an MO Observation from an ::Inat::Obs
  class MoObservationBuilder
    include NamingReasons
    include ImageHandling

    attr_reader :inat_obs, :user, :skipped_images, :unlicensed_obs,
                :created_image_ids

    MO_API_KEY_NOTES = InatImportsController::MO_API_KEY_NOTES

    # skeleton: build a placeholder that copies none of the iNat obs's
    # copyrightable content (description, observation field values).
    def initialize(inat_obs:, user:, skeleton: false,
                   external_site: nil, inat_import: nil)
      @inat_obs = inat_obs
      @user = user
      @import_others = inat_import&.import_others || false
      @skeleton = skeleton
      # The observer opted out of MO, so no photo is imported either.
      @opted_out = Inat::OptOut.opted_out?(inat_obs[:user])
      @external_site = external_site || ExternalSite.inaturalist
      @inat_import = inat_import
      @skipped_images = 0
      @unlicensed_obs = inat_obs[:license_code].blank? ? 1 : 0
      @created_image_ids = []
    end

    def mo_observation
      # Suppress per-naming notifications during import; the import job sends
      # one digest per interested user at the end instead (#4757).
      Naming.suppress_notifications do
        create_missing_identification_names
        create_observation
        add_external_link
        add_inat_images(inat_obs[:observation_photos])
        record_skeleton_omissions if @skeleton
        update_names_and_proposals
        add_inat_sequences unless @skeleton
      end
      @observation
    rescue StandardError => e
      # Remove incomplete Observation from the db
      @observation&.destroy
      raise(e)
    end

    private

    def create_observation
      @observation = Observation.create(new_obs_params)
      # Lead naming first so it wins calc_consensus ties (see consensus_naming).
      naming_plan.proposals.each do |proposal|
        add_naming_with_vote(name: proposal.name,
                             namer: namer_for(proposal.name),
                             value: proposal.vote)
      end
      @observation.log(:log_observation_created, user: user)
    end

    def new_obs_params # rubocop:disable Metrics/AbcSize
      { user: user,
        when: inat_obs.when,
        location: inat_obs.location,
        where: inat_obs.where,
        lat: inat_obs.lat, lng: inat_obs.lng,
        **inat_obs.public_gps_attributes,
        gps_hidden: inat_obs.gps_hidden,
        name_id: lead_name.id,
        specimen: inat_obs.specimen?,
        text_name: lead_name.text_name,
        notes: notes,
        placeholder: @skeleton,
        inat_import_id: @inat_import&.id,
        # A fresh import is a clean reflection by construction, so mark it
        # read-only now (#4214). The #4585 engine stamps the backlog later.
        reflected_at: Time.zone.now }.merge(collector_attrs)
    end

    # After the images, so a photo MO already had an image of (and so
    # attached) is not counted as not imported.
    def record_skeleton_omissions
      photo_ids = Inat::PhotoImporter.imported_photo_ids(@observation,
                                                         @external_site)
      @observation.update!(
        skeleton_omissions:
          inat_obs.skeleton_omissions(imported_photo_ids: photo_ids,
                                      opted_out: @opted_out)
      )
    end

    def notes
      if @skeleton
        inat_obs.skeleton_notes
      else
        inat_obs.notes
      end
    end

    # Link the collector to an MO user when the iNat collector (a custom
    # collector field, else the iNat login) matches a User#inat_username;
    # otherwise store the iNat name as free text. See PR #4452 / Joe.
    def collector_attrs
      Observation.resolve_collector(inat_obs.collector, owner: user,
                                                        match_inat: true).
        merge(collector_source: inat_obs.collector_source)
    end

    # The MO name for the iNat Observation Taxon, creating it if needed.
    def community_name
      resolved_obs_name
    end

    # The MO name for the iNat provisional-name observation field, or nil.
    # A separate proposal from the Observation Taxon. Creates the MO name if
    # absent.
    # NOTE: iNat users seem to add a prov name only when there's a sequence.
    def prov_name
      return nil if inat_obs.provisional_name.blank?

      @prov_name ||= find_or_create_prov_name
    end

    def find_or_create_prov_name
      find_or_create_name(parse_field(inat_obs.provisional_name))
    end

    def parse_field(str) = Inat::NameString.parse(str, taxon: inat_obs[:taxon])

    # The MO name for the iNat "Species Name Override" obs field, or nil. The
    # override outranks the provisional name and the Observation Taxon as the
    # lead (#4533). Returns nil - falling back to the provisional/Community
    # lead - when the override value can't be parsed or created as an MO Name.
    def override_name
      return @override_name if defined?(@override_name)

      @override_name =
        inat_obs.name_override.blank? ? nil : find_or_create_override_name
    end

    def find_or_create_override_name
      find_or_create_name(parse_field(inat_obs.name_override)) ||
        log_ignored_override("unparseable or uncreatable name")
    rescue StandardError => e
      log_ignored_override(e.message)
    end

    # Logs why an override was dropped (so a fall-back isn't silent) and
    # returns nil for the override lead. (#4533)
    def log_ignored_override(reason)
      Rails.logger.warn("InatImport: ignoring Species Name Override " \
                        "#{inat_obs.name_override.inspect}: #{reason}")
      nil
    end

    # Existing MO Name for the parsed name, else create it via the API (iNat
    # taxa/provisional names lack ICN ids). nil when the name won't parse.
    def find_or_create_name(parsed)
      return nil if parsed.nil? || parsed.text_name.blank?

      if Name.where(text_name: parsed.text_name).none?
        add_provisional_name(parsed)
      else
        best_mo_homonym(parsed.text_name)
      end
    end

    # The name proposed as the obs's consensus: the override name when present,
    # else the provisional name, else the Observation Taxon, corrected to its
    # preferred synonym when deprecated in MO. calc_consensus confirms it from
    # the votes, where it carries the highest weight. (#4212, #4533)
    def lead_name
      @lead_name ||= naming_plan.lead
    end

    # The namings to create and their votes, shared with the resync's
    # taxon engine (Inat::NamingPlan) so both propose the same names at
    # the same weights.
    def naming_plan
      @naming_plan ||= Inat::NamingPlan.new(
        community: community_name, provisional: prov_name,
        override: override_name, lead_vote: naming_vote
      )
    end

    # Confidence weight for the importer's lead (consensus) naming, set
    # from the iNat obs's signals (#4212).
    def naming_vote
      Inat::NamingPlan.lead_vote_for(
        quality_grade: inat_obs[:quality_grade],
        sequence_evidence: inat_obs.sequences.present?,
        provisional_evidence: prov_name.present? || inat_obs.provisional_taxon?
      )
    end

    # The proposer of a naming: the iNat user who suggested it when they're
    # an MO user, else the importer.
    def namer_for(name)
      return user unless suggested?(name)

      User.find_by(inat_username: suggester(suggestion(name))) || user
    end

    def add_external_link
      create_import_link(@observation, inat_obs[:id].to_s)
    end

    # Records import provenance as a polymorphic import ExternalLink on the
    # target (Observation or Image, #4299). The URL is derived from the
    # site's template + external_id, so none is stored.
    def create_import_link(target, external_id)
      ExternalLink.create!(
        user: user, target: target, external_site: @external_site,
        external_id: external_id, relationship: :import
      )
    rescue ActiveRecord::RecordInvalid => e
      # A second MO observation for one remote observation is the race
      # `Inat::ObservationImporter` expects to lose: raise what it
      # rescues, so the half-built observation is removed and the
      # import counts it as already imported. Anything else is logged
      # and the import carries on, as it did before.
      raise(ActiveRecord::RecordNotUnique.new(e.message)) if
        duplicate_remote_record?(e.record)

      Rails.logger.warn(
        "InatImport: failed to create ExternalLink for " \
        "#{target.class} #{target.id} (iNat #{external_id}): #{e.message}"
      )
    end

    def duplicate_remote_record?(record)
      record.errors.of_kind?(:base,
                             :validate_one_import_per_remote_record)
    end

    def create_missing_identification_names
      inat_obs[:identifications].each do |ident|
        taxon = Inat::Taxon.new(ident[:taxon])
        next unless taxon.importable?
        next if taxon.name.present?

        create_mo_name(taxon)
      end
    end

    def resolved_obs_name
      @resolved_obs_name ||=
        inat_obs.name ||
        create_mo_name(Inat::Taxon.new(inat_obs[:taxon])) ||
        Name.unknown
    end

    def create_mo_name(taxon)
      post_name(**taxon.mo_name_params)
    end

    def add_provisional_name(parsed_prov_name)
      post_name(name: parsed_prov_name.search_name, rank: parsed_prov_name.rank)
    end

    def post_name(name:, rank:)
      params = { method: :post, action: :name,
                 api_key: user_api_key,
                 name: name,
                 rank: rank }
      api = API2.execute(params)
      return api.results.first unless api.errors.any?
      return name_with_trusted_rank(name, rank) if rank_parse_error?(api)

      raise("Failed to create name #{name.inspect}: " \
            "#{api.errors.join(", ")}")
    end

    def rank_parse_error?(api)
      api.errors.any? do |e|
        e.is_a?(API2::NameDoesntParse) || e.is_a?(API2::NameWrongForRank)
      end
    end

    # iNat's declared rank is authoritative even when the name string
    # conflicts with MO's rank-guessing heuristic (e.g. suffix collisions
    # like "-ineae" matching Suborder before Tribe, as with
    # "Leucocoprineae"). This bypasses only this internal fallback; the
    # public Name-creation API's parse check is unchanged for other
    # callers.
    def name_with_trusted_rank(name, rank)
      Name.create_with_trusted_rank(user, name, rank) ||
        raise("Failed to create name #{name.inspect} at rank #{rank}")
    end

    def user_api_key
      APIKey.find_or_create_verified(user: user, notes: MO_API_KEY_NOTES).key
    end

    def update_names_and_proposals
      Observation::NamingConsensus.new(@observation).calc_consensus(user)
    end

    def add_naming_with_vote(name:, namer:, value:)
      # Reuse the namer's existing naming for this name rather than stacking
      # a duplicate -- a re-import (or a re-run of this builder) otherwise
      # left the observation with identical namings (#5186).
      # Stamped with the site so the resync's taxon engine can tell these
      # source-derived rows from a person's (#4215).
      naming = @observation.namings.find_by(user: namer, name: name) ||
               Naming.create!(
                 observation: @observation, user: namer, name: name,
                 external_site: @external_site,
                 reasons: { 2 => used_references_explanation(name) }
               )

      # source_value records what the source said, so a later change
      # by the observer is visible to the resync as a divergence
      # rather than needing the stamp to be surrendered (#5480).
      vote = Vote.find_or_initialize_by(naming: naming, user: user)
      vote.update!(observation: @observation, value: value,
                   source_value: value,
                   external_site: @external_site)
      # An ObservationView is needed even though no one has viewed this obs.
      ObservationView.find_or_create_by(observation: @observation,
                                        user: user) do |view|
        view.last_view = vote.updated_at
        view.reviewed = 1
      end
    end

    def suggested?(name)
      inat_ids = inat_obs[:identifications].map { |id| id[:taxon][:name] }
      inat_ids.include?(name.text_name)
    end

    def suggester_with_date(name)
      # The iNat user who suggested the name
      suggestion = suggestion(name)
      "#{:naming_reason_suggested_on_inat.l(user: suggester(suggestion))} " \
        "#{suggestion[:created_at]}"
    end

    def suggestion(name)
      inat_obs[:identifications].
        find { |id| id[:taxon][:name] == name.text_name }
    end

    # iNat login of the iNat user who suggested the id on iNat
    def suggester(suggestion)
      suggestion[:user][:login]
    end

    # id: :desc as a final tiebreaker -- without it, two Names tied
    # on both deprecated and created_at have no stable order, so
    # which one .first returns could differ from what
    # TaxonSync#parsed_name resolves for the same text_name on a
    # later resync, even though both use the same ordering (#5499).
    def best_mo_homonym(text_name)
      Name.where(text_name: text_name).
        order(deprecated: :asc, created_at: :desc, id: :desc).
        first
    end

    # Direct creation, not API2: sequences on a reflection are
    # source-owned, so the API rejects native adds
    # (ObservationIsReadOnly) -- the import, like the resync, is the
    # source writing its data. An invalid iNat value is skipped, as
    # the API2 path silently did.
    def add_inat_sequences
      inat_obs.sequences.each do |sequence|
        @observation.sequences.create(
          user: @observation.user,
          locus: sequence[:locus],
          bases: sequence[:bases],
          archive: sequence[:archive],
          accession: sequence[:accession].to_s,
          notes: sequence[:notes].to_s
        )
      end
    end
  end
end
