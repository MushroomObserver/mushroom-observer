# frozen_string_literal: true

module Observation::Scopes # rubocop:disable Metrics/ModuleLength
  # This is using Concern so we can define the scopes in this included module.
  extend ActiveSupport::Concern

  # Confidence levels for vote_cache filtering
  CONFIDENCE_LEVELS = [3.0, 2.0, 1.0, 0.0, -1.0, -2.0, -3.0].freeze

  # NOTE: To improve Coveralls display, avoid one-line stabby lambda scopes.
  # Two line stabby lambdas are OK, it's just the declaration line that will
  # always show as covered.
  included do
    # default ordering for index queries
    scope :order_by_default,
          -> { order_by(::Query::Observations.default_order) }
    # The order used on the home page
    scope :by_activity,
          -> { order_by(:rss_log) }

    # Extra timestamp scopes for when Observation found.
    # These are mostly aliases for `date` scopes.
    scope :found_on, lambda { |ymd_string|
      on_date(ymd_string)
    }
    scope :found_after, lambda { |ymd_string|
      date_after(ymd_string)
    }
    scope :found_before, lambda { |ymd_string|
      date_before(ymd_string)
    }
    scope :found_between, lambda { |early, late|
      date(early, late)
    }

    # NOTE: `Observation.no_notes` evaluates to '--- {}\n' because it's to_yaml.
    # This is unlike other models with notes. This scope could be simpler:
    #       ->(bool = true) { not_blank_condition(Observation[:notes], bool:) }
    scope :has_notes, lambda { |bool = true|
      if bool.to_s.to_boolean == true
        where.not(notes: no_notes)
      else
        where(notes: no_notes)
      end
    }
    scope :notes_has,
          ->(phrase) { search_columns(Observation[:notes], phrase) }

    scope :has_notes_field,
          ->(field) { where(notes_field_presence_condition(field)) }
    scope :has_notes_fields, lambda { |fields|
      return if (fields = [fields].flatten).empty?

      fields.map! { |field| notes_field_presence_condition(field) }
      conditions = fields.shift
      fields.each { |field| conditions = conditions.or(field) }
      where(conditions)
    }

    # Observations missing every one of the given fields; the inverse of
    # has_notes_fields for a single field.
    scope :lacks_notes_fields, lambda { |fields|
      return if (fields = [fields].flatten).empty?

      missing = fields.map { |field| notes_field_presence_condition(field).not }
      where(Observation[:notes].eq(nil).or(missing.reduce(:and)))
    }

    # The occurrence_ filters test each group of duplicates as a whole,
    # as the index shows it: an Occurrence matches when any member does,
    # and its "false" side is the Occurrences where no member does. An
    # Observation in no Occurrence is a group by itself.
    scope :occurrence_has_lat_lng, lambda { |bool = true|
      occurrence_condition(Observation.unscoped.where.not(lat: nil), bool)
    }

    scope :occurrence_has_images, lambda { |bool = true|
      occurrence_condition(Observation.unscoped.where.not(thumb_image_id: nil),
                           bool)
    }

    # A machine read of a Field Slip photo shows a collector, which an
    # unread slip does not, whatever collector the Observation carries.
    scope :occurrence_has_slip_collector, lambda { |bool = true|
      occurrence_condition(Observation.unscoped.with_slip_read("Collector"),
                           bool)
    }

    scope :occurrence_has_herbarium_records, lambda { |bool = true|
      occurrence_condition(
        Observation.unscoped.joins(:observation_herbarium_records), bool
      )
    }

    scope :occurrence_has_sequences, lambda { |bool = true|
      occurrence_condition(Observation.unscoped.joins(:sequences), bool)
    }

    scope :occurrence_has_notes_fields, lambda { |fields|
      members = Observation.unscoped.with_filled_notes_fields(fields)
      occurrence_condition(members, true)
    }

    scope :occurrence_lacks_notes_fields, lambda { |fields|
      members = Observation.unscoped.with_filled_notes_fields(fields)
      occurrence_condition(members, false)
    }

    # Like has_notes_fields, but a key stored with an empty or nil value
    # does not count.
    scope :with_filled_notes_fields, lambda { |fields|
      return if (fields = [fields].flatten).empty?

      where(fields.map { |field| notes_field_filled_condition(field) }.
            reduce(:or))
    }

    # A group with GPS, or with a member at a specific-site Location.
    scope :occurrence_has_specific_site, lambda { |bool = true|
      members = Observation.unscoped.where.not(lat: nil).or(
        Observation.unscoped.where(location_id: Location.specific_site.
                                                select(:id))
      )
      occurrence_condition(members, bool)
    }

    # Observations with a photo whose completed Field Slip read has the
    # given slip field filled in.
    scope :with_slip_read, lambda { |slip_field|
      path = Arel::Nodes.build_quoted("$.fields.#{slip_field.to_json}")
      value = Arel::Nodes::NamedFunction.new(
        "JSON_UNQUOTE",
        [Arel::Nodes::NamedFunction.new("JSON_EXTRACT",
                                        [FieldSlipExtract[:data], path])]
      )
      joins(images: :field_slip_extracts).
        where(FieldSlipExtract[:status].eq("complete")).
        where(value.not_in(["", "null"])).distinct
    }

    # FOR FUTURE REFERENCE
    # The "advanced search" scope for "content". Unexpectedly, merge/or is
    # faster than concatting the Obs and Comment columns together.
    # scope :advanced_search, lambda { |phrase|
    #   comments = Observation.comments_has(phrase).map(&:id)
    #   notes_has(phrase).distinct.
    #     or(Observation.where(id: comments).distinct)
    # }

    # Checks Name[:search_name], which includes the author (unlike
    # Observation[:text_name]) and is not cached on the obs. Read through
    # the FULLTEXT indexes, so a term matches a whole word or a word
    # prefix: "psilocy" finds Psilocybe, "ilocyb" does not.
    scope :pattern, lambda { |phrase|
      exact_match_or(phrase) do
        search = SearchParams.new(phrase: phrase)
        rel = distinct
        search.goods.each { |good| rel = rel.where(fulltext_in(good)) }
        search.bads.each { |bad| rel = rel.where.not(fulltext_in([bad])) }
        rel
      end
    }
    # More comprehensive search of Observation fields + Name.search_name,
    # (plus comments ?).
    # scope :search_content_and_associations, lambda { |phrase|
    #   ids = Name.search_name_has(phrase).
    #         includes(:observations).map(&:observations).flatten.uniq
    #   ids += Observation.search_content_except_notes(phrase).map(&:id)
    #   ids += Observation.comments_has(phrase).map(&:id)
    #   where(id: ids).distinct
    # }

    # Query parses "yes" and "no", "on" and "off" to boolean. nil ignored.
    scope :lichen, lambda { |bool = true|
      case bool
      when true
        where(Observation[:lifeform].matches("%lichen%"))
      when false
        where(Observation[:lifeform].does_not_match("% lichen %"))
      end
    }

    # rubocop:disable MO/NoLongCommentBlock
    # Filters for confidence on vote_cache scale -3.0..3.0
    # To translate percentage to vote_cache: (val.to_f / (100 / 3))
    #
    # Single value behavior:
    # - 0.0 (No Opinion): Exact match
    # - Positive values: Range from (next_lower, value] - e.g., "Promising"
    #   searches for vote_cache > 1.0 AND <= 2.0
    # - Negative values: Range from [value, next_higher) - e.g., "Not Likely"
    #   searches for vote_cache >= -2.0 AND < -1.0
    #
    # Range behavior combines the lower bound from min with upper bound
    # from max:
    # - "Promising" to "I'd Call It That": vote_cache > 1.0 AND <= 3.0
    # - "Not Likely" to "Promising": vote_cache >= -2.0 AND <= 2.0
    # rubocop:enable MO/NoLongCommentBlock
    scope :confidence, lambda { |min, max = nil|
      min, max = min if min.is_a?(Array)

      if max.nil? || max == min
        confidence_single_value(min.to_f)
      else
        confidence_range(min.to_f, max.to_f)
      end
    }

    scope :needs_naming, lambda { |user|
      needs_naming_generally.not_reviewed_by_user(user).distinct
    }
    scope :needs_naming_generally,
          ->(bool = true) { where(needs_naming: bool) }
    # Use this definition when running script to populate the column:
    # scope :has_no_confident_species_name, lambda {
    #   with_name_above_genus.or(has_no_confident_name)
    # }
    scope :with_name_above_genus,
          -> { where(name_id: Name.with_rank_above_genus) }
    scope :has_no_confident_name,
          -> { where(vote_cache: ..0) }
    scope :with_vote_by_user, lambda { |user|
      user_id = user.is_a?(Integer) ? user : user&.id
      joins(:votes).where(votes: { user_id: user_id })
    }
    scope :without_vote_by_user, lambda { |user|
      where.not(id: Observation.with_vote_by_user(user))
    }
    scope :reviewed_by_user, lambda { |user|
      user_id = user.is_a?(Integer) ? user : user&.id
      joins(:observation_views).
        where(observation_views: { user_id: user_id, reviewed: 1 })
    }
    scope :not_reviewed_by_user, lambda { |user|
      user_id = user.is_a?(Integer) ? user : user&.id
      where.not(
        id: ObservationView.where(user_id: user_id, reviewed: 1).
            where.not(observation_id: nil).
            select(:observation_id)
      )
    }
    # Higher taxa: returns narrowed-down group of id'd obs,
    # in higher taxa under the given taxon
    # scope :needs_naming_by_taxon, lambda { |user, name|
    #   name_plus_subtaxa = Name.names(lookup: name, include_subtaxa: true)
    #   subtaxa_above_genus = name_plus_subtaxa.with_rank_above_genus
    #   lower_subtaxa = name_plus_subtaxa.with_rank_at_or_below_genus

    #   where(name_id: subtaxa_above_genus).or(
    #     Observation.where(name_id: lower_subtaxa).and(
    #       Observation.where(vote_cache: ..0)
    #     )
    #   ).without_vote_by_user(user).not_reviewed_by_user(user).distinct
    # }

    scope :has_name, lambda { |bool = true|
      if bool.to_s.to_boolean == true
        where.not(name: Name.unknown)
      else
        where(name: Name.unknown)
      end
    }
    # Accepts either a Name instance, a string, or an id as the first argument.
    #  Other args:
    #  - include_synonyms: boolean
    #  - include_subtaxa: boolean
    #  - include_immediate_subtaxa: boolean
    #  - exclude_original_names: boolean
    #  - include_all_name_proposals: boolean
    #  - exclude_consensus: boolean
    #
    scope :names, lambda { |lookup:, **args|
      if args[:include_all_name_proposals] == false &&
         args[:exclude_consensus] == true
        return none
      end

      # Next, lookup names, plus synonyms and subtaxa if requested
      lookup_args = args.slice(:include_synonyms,
                               :include_misspellings,
                               :include_subtaxa,
                               :include_immediate_subtaxa,
                               :exclude_original_names)
      name_ids = Lookup::Names.new(lookup, **lookup_args).ids
      return none unless name_ids

      scope = all
      # Query, with possible join to Naming. Mutually exclusive options:
      if args[:include_all_name_proposals] || args[:exclude_consensus]
        scope = scope.joins(:namings).where(namings: { name_id: name_ids })
        scope = scope.where.not(name_id: name_ids) if args[:exclude_consensus]
      else
        scope = scope.where(name_id: name_ids)
      end
      scope.distinct
    }
    # Observations with the given Name (or a synonym) proposed but not
    # consensus'd -- the "look-alikes" page linked from a Name's show
    # page, and (same filter) the "Observations of other taxa where
    # this taxon was proposed" Name-page tab.
    scope :look_alikes, lambda { |name_id|
      names(lookup: name_id, include_synonyms: true,
            include_all_name_proposals: true, exclude_consensus: true)
    }
    # Observations of subtaxa of the parent of the given name.
    scope :related_taxa, lambda { |name_id|
      names(lookup: Name.parent_ids_for(name_id), include_subtaxa: true)
    }
    # Observations of this taxon under any name -- the given
    # text_name/search_name/id or any of its synonyms. Named
    # `any_name`, not `name` -- a `name` scope would collide with
    # `Class#name` (Observation.name is Ruby's own class-name reader,
    # called throughout Rails internals).
    scope :any_name, lambda { |name_strs|
      names(lookup: name_strs, include_synonyms: true)
    }
    # Observations where this exact Name was proposed (via Namings),
    # regardless of consensus.
    scope :name_proposed, lambda { |name_strs|
      names(lookup: name_strs, include_all_name_proposals: true)
    }
    # Observations whose consensus is this Name -- no synonyms, no
    # proposed-but-not-consensus matches.
    scope :this_name, lambda { |name_strs|
      names(lookup: name_strs)
    }
    # Observations under other names -- expands to the synonym set,
    # excluding this Name itself.
    scope :other_names, lambda { |name_strs|
      names(lookup: name_strs, include_synonyms: true,
            exclude_original_names: true)
    }
    scope :names_like,
          ->(name) { where(name: Name.text_name_has(name)) }

    # Discriminator + payload shape for the identify page's clade/region
    # autocompleter, which submits `identify_filter[type]`/
    # `identify_filter[term]` under one field pair (a single swappable
    # widget, not separate clade/region inputs). Mirrors Comment#target's
    # type-dispatched scope.
    scope :identify_filter, lambda { |filter|
      case filter[:type]&.to_sym
      when :clade
        clade(filter[:term])
      when :region
        region(filter[:term])
      else
        none
      end
    }

    # This should really be clades/clade, but changing user prefs/filters and
    # autocompleters is very involved, requires migration and script.
    scope :clade, lambda { |clades|
      clades = [clades].flatten
      clades.map! { |val| one_clade(val) }
      or_clause(*clades).distinct
    }
    # For above-genus clades the membership predicate runs against
    # `names.classification` (8 MB scan) rather than the now-removed
    # `observations.classification` cache (was 73 MB). The matching
    # `name_ids` are then joined back to observations through the
    # existing `name_id` index. Discussion #4163 — measured 5-9× faster
    # than the old in-place LIKE on observations even before dropping
    # the cache.
    scope :one_clade, lambda { |val|
      # parse_name_and_rank defined below
      text_name, rank = parse_name_and_rank(val)

      if Name.ranks_above_genus.include?(rank)
        name_ids = Name.where(text_name: text_name).
                   or(Name.where(
                        Name[:classification].
                          matches("%#{rank}: _#{text_name}_%")
                      )).select(:id)
        where(name_id: name_ids)
      else
        where(text_name: text_name).or(
          where(Observation[:text_name].matches("#{text_name} %"))
        )
      end
    }

    # used for preloading values in the create obs form. call with `.last`
    scope :recent_by_user, lambda { |user|
      includes(:location, :projects, :species_lists).
        where(user_id: user.id).reorder(:created_at)
    }

    scope :is_collection_location,
          ->(bool = true) { where(is_collection_location: bool) }
    scope :has_public_lat_lng, lambda { |bool = true|
      if bool.to_s.to_boolean == true
        where(gps_hidden: false).where.not(lat: nil)
      else
        where(gps_hidden: true).or(where(lat: nil))
      end
    }

    scope :has_location, lambda { |bool = true|
      presence_condition(Observation[:location_id], bool:)
    }
    scope :location_undefined, lambda { |_bool = true|
      has_location(false).where.not(where: nil).group(:where).
        order(Observation[:where].count.desc, Observation[:id].desc)
    }
    scope :mappable,
          -> { where.not(location: nil).or(where.not(lat: nil)) }
    scope :unmappable,
          -> { where(location: nil).and(where(lat: nil)) }
    scope :has_geolocation,
          ->(bool = true) { presence_condition(Observation[:lat], bool:) }

    # This should really be regions/region, but changing user prefs/filters and
    # autocompleters is very involved, requires migration and script.
    scope :region, lambda { |place_names|
      place_names = [place_names].flatten
      place_names.map! { |val| one_region(val) }
      or_clause(*place_names).distinct
    }
    scope :one_region, lambda { |place_name|
      region = Location.reverse_name_if_necessary(place_name)

      if Location.understood_continent?(region)
        countries = Location.countries_in_continent(region)
        where(Observation[:where] =~ ", (#{countries.join("|")})$")
      else
        where(Observation[:where].matches("%#{region}"))
      end
    }
    scope :locations, lambda { |lookup:, **args|
      lookup_args = args.slice(:include_sub_locations)
      location_ids = Lookup::Locations.new(lookup, **lookup_args).ids
      where(location: location_ids).distinct
    }
    # This is the new default search scope for observations by location:
    # returns all observations whose lat/lng or location_lat/lng are
    # within the box(es) of the given locations, plus any observation
    # directly labeled with one of them -- a label match always counts,
    # even when the obs's GPS/cached center falls outside the
    # location's drawn box (e.g. a box that doesn't fully enclose a
    # pinned point, or an uncached/vague location).
    scope :within_locations, lambda { |locations|
      locs = ::Lookup::Locations.new(locations).instances
      return none if locs.blank?

      in_boxes = locs.map { |location| in_box(**location.bounding_box) }
      where(location: locs).distinct.or(or_clause(*in_boxes).distinct)
    }
    # Pass Box kwargs (:north, :south, :east, :west), any order.
    # By default this scope selects only obs either with lat/lng or with useful
    # locations, where we have cached the location center point on the obs.
    # As a utility convenience, you can pass `vague: true` to include all obs,
    # including those with vague (huge) locations.
    scope :in_box, lambda { |**args|
      box = Mappable::Box.new(**args.except(:vague))
      return none unless box.valid?

      if box.straddles_180_deg?
        in_box_over_dateline(**args)
      else
        in_box_regular(**args)
      end
    }
    # mostly a helper for in_box
    scope :in_box_over_dateline, lambda { |**args|
      include_vague_locations = args[:vague] || false
      box = Mappable::Box.new(**args.except(:vague))
      return none unless box.valid?

      scope = all
      if include_vague_locations
        # this join is necessary for the `or` condition, which requires it
        scope.left_outer_joins(:location).gps_in_box_over_dateline(box).
          or(scope.associated_location_center_in_box_over_dateline(box))
      else
        scope.gps_in_box_over_dateline(box).
          or(scope.cached_location_center_in_box_over_dateline(box))
      end
    }
    # In these the box.east edge is in the w hemisphere, -180..
    #      and the box.west edge is in the e hemisphere, ..180
    scope :gps_in_box_over_dateline, lambda { |box|
      # Exclude obs from the GPS-match path when their GPS shouldn't
      # be trusted for search: gps_hidden leaks private coords, and
      # gps_dubious (>50 km from the obs's own location bbox) lets
      # mislabeled or lab-photo GPS leak into location searches
      # (#4159). These obs can still match via the location-center
      # path.
      where(Observation[:gps_hidden].eq(false).
            or(Observation[:gps_hidden].eq(nil))).
        where(Observation[:gps_dubious].eq(false)).
        where(
          (Observation[:lat] >= box.south).
          and(Observation[:lat] <= box.north).
          and(Observation[:lng] >= box.west).
          or(Observation[:lng] <= box.east)
        ).distinct
    }
    # The "lat IS NULL OR gps_hidden OR gps_dubious" predicate is
    # Arel-ugly inline, so pull it out. Obs whose GPS isn't
    # search-trusted — no lat, private, or contradicting the
    # labeled location — fall back to the location center path so
    # they stay reachable via in_box (#4159).
    def self.gps_untrusted_for_search
      Observation[:lat].eq(nil).
        or(Observation[:lng].eq(nil)).
        or(Observation[:gps_hidden].eq(true)).
        or(Observation[:gps_dubious].eq(true))
    end

    scope :cached_location_center_in_box_over_dateline, lambda { |box|
      where(
        gps_untrusted_for_search.
        and(Observation[:location_lat] >= box.south).
        and(Observation[:location_lat] <= box.north).
        and(Observation[:location_lng] >= box.west).
        or(Observation[:location_lng] <= box.east)
      ).distinct
    }
    scope :associated_location_center_in_box_over_dateline, lambda { |box|
      left_outer_joins(:location).
        where(
          gps_untrusted_for_search.
          and(Location[:center_lat] >= box.south).
          and(Location[:center_lat] <= box.north).
          and(Location[:center_lng] >= box.west).
          or(Location[:center_lng] <= box.east)
        ).distinct
    }
    # mostly a helper for in_box
    scope :in_box_regular, lambda { |**args|
      include_vague_locations = args[:vague] || false
      box = Mappable::Box.new(**args.except(:vague))
      return none unless box.valid?

      scope = all
      if include_vague_locations
        # this join is necessary for the `or` condition, which requires it
        scope.left_outer_joins(:location).gps_in_box(box).
          or(scope.associated_location_center_in_box(box))
      else
        scope.gps_in_box(box).or(
          scope.cached_location_center_in_box(box)
        )
      end
    }
    scope :gps_in_box, lambda { |box|
      # Exclude obs from the GPS-match path when their GPS shouldn't
      # be trusted for search — see gps_in_box_over_dateline above
      # for the full reasoning (#4159).
      where(Observation[:gps_hidden].eq(false).
            or(Observation[:gps_hidden].eq(nil))).
        where(Observation[:gps_dubious].eq(false)).
        where(
          (Observation[:lat] >= box.south).
          and(Observation[:lat] <= box.north).
          and(Observation[:lng] <= box.east).
          and(Observation[:lng] >= box.west)
        ).distinct
    }
    scope :cached_location_center_in_box, lambda { |box|
      # odd! AR will toss entire condition if below order is west, east
      where(
        gps_untrusted_for_search.
        and(Observation[:location_lat] >= box.south).
        and(Observation[:location_lat] <= box.north).
        and(Observation[:location_lng] <= box.east).
        and(Observation[:location_lng] >= box.west)
      ).distinct
    }
    scope :associated_location_center_in_box, lambda { |box|
      left_outer_joins(:location).
        where(
          gps_untrusted_for_search.
          and(Location[:center_lat] >= box.south).
          and(Location[:center_lat] <= box.north).
          and(Location[:center_lng] <= box.east).
          and(Location[:center_lng] >= box.west)
        ).distinct
    }
    # Pass kwargs (:north, :south, :east, :west), any order
    scope :not_in_box, lambda { |**args|
      box = Mappable::Box.new(**args.except(:vague))
      return Observation.all unless box.valid?

      # should be in_box(**args).invert_where
      if box.straddles_180_deg?
        not_in_box_over_dateline(**args)
      else
        not_in_box_regular(**args)
      end
    }
    # helper for not_in_box
    scope :not_in_box_over_dateline, lambda { |**args|
      box = Mappable::Box.new(**args.except(:vague))
      return Observation.all unless box.valid?

      where(
        Observation[:lat].eq(nil).
        or(Observation[:lat] < box.south).or(Observation[:lat] > box.north).
        or((Observation[:lng] < box.west).and(Observation[:lng] > box.east))
      )
    }
    # helper for not_in_box
    scope :not_in_box_regular, lambda { |**args|
      box = Mappable::Box.new(**args.except(:vague))
      return Observation.all unless box.valid?

      where(
        Observation[:lat].eq(nil).
        or(Observation[:lat] < box.south).or(Observation[:lat] > box.north).
        or(Observation[:lng] < box.west).or(Observation[:lng] > box.east)
      )
    }
    scope :in_box_of_max_area, lambda { |**args|
      args[:area] ||= MO.obs_location_max_area

      joins(:location).where(Location[:box_area].lteq(args[:area])).distinct
    }
    scope :in_box_gt_max_area, lambda { |**args|
      args[:area] ||= MO.obs_location_max_area

      joins(:location).where(Location[:box_area].gt(args[:area])).distinct
    }
    # The two halves of `Location.update_box_area_and_center_columns`,
    # narrowed to the rows it would change. `is_distinct_from` is
    # null-aware, so an observation with no cached centre counts
    # as disagreeing with its location.
    scope :in_box_of_max_area_needing_center, lambda { |**args|
      in_box_of_max_area(**args).
        where(Observation[:location_lat].
              is_distinct_from(Location[:center_lat]).
              or(Observation[:location_lng].
                 is_distinct_from(Location[:center_lng])))
    }
    scope :in_box_gt_max_area_with_center, lambda { |**args|
      in_box_gt_max_area(**args).
        where(Observation[:location_lat].not_eq(nil).
              or(Observation[:location_lng].not_eq(nil)))
    }

    # content filter
    scope :has_images, lambda { |bool = true|
      presence_condition(Observation[:thumb_image_id], bool:)
    }
    # content filter — uses occurrence-level has_specimen when available
    scope :has_specimen, lambda { |bool = true|
      occ_specimen = Occurrence.where(
        Occurrence[:id].eq(Observation[:occurrence_id])
      ).select(:has_specimen).arel
      coalesce = Arel::Nodes::NamedFunction.new(
        "COALESCE", [Arel.sql("(#{occ_specimen.to_sql})"),
                     Observation[:specimen]]
      )
      where(coalesce.eq(bool))
    }

    # content filter — true if observation belongs to a
    # multi-observation occurrence (not just a field slip link)
    scope :has_occurrence, lambda { |bool = true|
      multi_occ_ids = Observation.where.not(occurrence_id: nil).
                      group(:occurrence_id).
                      having("COUNT(*) > 1").select(:occurrence_id)
      if bool
        where(Observation[:occurrence_id].in(multi_occ_ids.arel))
      else
        where(
          Observation[:occurrence_id].eq(nil).or(
            Observation[:occurrence_id].not_in(multi_occ_ids.arel)
          )
        )
      end
    }

    scope :has_sequences, lambda { |bool = true|
      joined_relation_condition(:sequences, bool:)
    }

    # Exclude observations that belong to an occurrence but are not the
    # primary. Used by reports/exports to avoid double-counting.
    # Invariant: single-observation occurrences always have their sole
    # observation as primary, so this check covers them correctly.
    scope :exclude_non_primary, lambda {
      left_outer_joins(:occurrence).where(
        Observation[:occurrence_id].eq(nil).or(
          Occurrence[:primary_observation_id].eq(Observation[:id])
        )
      )
    }

    # Drop a non-primary member only when its primary is in the same
    # result set -- dropping it unconditionally hides a member from
    # every list its primary can't appear in (a user's observations
    # list, an advanced search by user, an import's results). The
    # subquery is first narrowed to primaries of occurrences holding
    # a non-primary member (~1,852 occurrences vs. 643,000
    # observations); asking the filters about every row instead
    # costs a flat ~260ms whenever the query reads past a LIMIT.
    scope :exclude_non_primary_when_primary_present, lambda {
      members = Observation.arel_table.alias("members")
      contested = Occurrence.joins(
        Occurrence.arel_table.join(members).
          on(members[:occurrence_id].eq(Occurrence[:id]).
             and(members[:id].not_eq(Occurrence[:primary_observation_id]))).
          join_sources
      ).distinct.select(:primary_observation_id)

      present = where(id: contested).select(:id)
      left_outer_joins(:occurrence).where(
        Observation[:occurrence_id].eq(nil).
          or(Occurrence[:primary_observation_id].eq(Observation[:id])).
          or(Occurrence[:primary_observation_id].not_in(present.arel))
      )
    }

    scope :has_field_slip, lambda { |bool = true|
      if bool
        joins(:occurrence).where.not(occurrences: { field_slip_id: nil })
      else
        left_outer_joins(:occurrence).where(
          Observation[:occurrence_id].eq(nil).or(
            Occurrence[:field_slip_id].eq(nil)
          )
        )
      end
    }
    # Deprecated: use has_field_slip. Kept for backwards compatibility
    # with existing bookmarked searches and URLs.
    scope :has_field_slips, ->(bool = true) { has_field_slip(bool) }

    scope :has_collection_numbers, lambda { |bool = true|
      joined_relation_condition(:collection_numbers, bool:)
    }

    # For activerecord subqueries, no need to pre-map the primary key (id)
    # but Lookup has to return something. Ids are cheapest.
    # Observations linking any of these Participants, in any role.
    scope :participants, lambda { |participants|
      ids = Lookup::Participants.new(participants).ids
      where(id: ObservationParticipant.where(participant_id: ids).
                select(:observation_id))
    }
    # Observations whose collected Participant is linked to one of
    # these Users' accounts.
    scope :collected_by, lambda { |users|
      ids = Lookup::Users.new(users).ids
      where(id: ObservationParticipant.collected.joins(:participant).
                where(participants: { user_id: ids }).select(:observation_id))
    }
    scope :herbaria, lambda { |herbaria|
      h_ids = Lookup::Herbaria.new(herbaria).ids
      joins(observation_herbarium_records: :herbarium_record).
        where(herbarium_records: { herbarium: h_ids }).distinct
    }
    scope :herbarium_records, lambda { |records|
      hr_ids = Lookup::HerbariumRecords.new(records).ids
      joins(:observation_herbarium_records).
        where(observation_herbarium_records: { herbarium_record: hr_ids }).
        distinct
    }
    scope :projects, lambda { |projects|
      project_ids = Lookup::Projects.new(projects).ids
      joins(:project_observations).
        where(project_observations: { project: project_ids }).distinct
    }
    scope :project_lists, lambda { |projects|
      project_ids = Lookup::Projects.new(projects).ids
      joins(species_lists: :project_species_lists).
        where(project_species_lists: { project: project_ids }).distinct
    }
    # Every observation violating at least one of the given project's
    # configured constraints (date range, bbox, target names, target
    # locations). See the project_*_violation_ids class methods below
    # for the per-kind logic.
    scope :project_violations, lambda { |project|
      project = Project.find(project) unless project.is_a?(Project)
      return none unless project.constraints?

      where(id: project_violation_ids(project)).includes(:name, :location).
        order_by(:name)
    }
    # Observations matching the given project's target names/
    # locations, within its date range and bbox when it has one --
    # regardless of whether they're already in the project. See the
    # project_candidate_* class methods below for the per-kind logic.
    scope :project_candidates, lambda { |project|
      project = Project.find(project) unless project.is_a?(Project)
      name_ids = project_candidate_name_ids(project)
      loc_ids = project_candidate_location_ids(project)
      return none if name_ids.nil? && loc_ids.nil?

      scope = if name_ids && loc_ids
                where(id: name_ids).where(id: loc_ids)
              elsif name_ids
                where(id: name_ids)
              else
                where(id: loc_ids)
              end
      scope = project_constrain_to_date_range(scope, project)
      project_constrain_to_bbox(scope, project).order(created_at: :desc)
    }
    # project_candidates, minus observations already in the project
    # or already excluded from it. Backs the project Updates tab's
    # default list and its badge count.
    scope :project_new_candidates, lambda { |project|
      project = Project.find(project) unless project.is_a?(Project)
      project_candidates(project).
        where.not(id: project.observations.select(:id)).
        where.not(id: project_excluded(project).select(:id))
    }
    # Observations the project holds that nobody has looked at:
    # what arrived unattended, from MO or from iNaturalist
    # (#5853).
    scope :project_unreviewed, lambda { |project|
      project = Project.find(project) unless project.is_a?(Project)
      joins(:project_observations).
        where(project_observations: { project: project,
                                      unreviewed: true }).
        order(created_at: :desc)
    }
    # The project's review page: what wants a person's attention,
    # whether it is waiting to be added or waiting to be looked
    # at. One list, each row carrying the action its state calls
    # for -- keeping the two apart is complexity the page does
    # not need (#5853). Matched by id on both sides, since the
    # two scopes join differently and `or` wants one shape.
    scope :project_review_queue, lambda { |project|
      project = Project.find(project) unless project.is_a?(Project)
      where(id: project_new_candidates(project).select(:id)).
        or(where(id: project_unreviewed(project).select(:id))).
        order(created_at: :desc)
    }
    # Observations the given project's admin has excluded from its
    # Updates tab candidate list. Read-only; use
    # Project#exclude_observation/#include_observation! to mutate.
    scope :project_excluded, lambda { |project|
      project = Project.find(project) unless project.is_a?(Project)
      joins(:project_excluded_observations).
        where(project_excluded_observations: { project: project }).
        order(created_at: :desc)
    }
    scope :species_lists, lambda { |species_lists|
      spl_ids = Lookup::SpeciesLists.new(species_lists).ids
      joins(:species_list_observations).
        where(species_list_observations: { species_list: spl_ids }).distinct
    }
    scope :external_sites, lambda { |sites|
      site_ids = Lookup::ExternalSites.new(sites).ids
      joins(:external_links).
        where(external_links: { external_site: site_ids }).distinct
    }

    scope :inat_import, lambda { |inat_import|
      where(inat_import_id: inat_import)
    }

    scope :image_query, lambda { |hash|
      joins(:images).subquery(:Image, hash)
    }
    scope :location_query, lambda { |hash|
      joins(:location).subquery(:Location, hash)
    }
    scope :name_query, lambda { |hash|
      joins(:name).subquery(:Name, hash)
    }
    scope :sequence_query, lambda { |hash|
      joins(:sequences).subquery(:Sequence, hash)
    }

    # `Descriptions::List#visible?` reads each description's `.user`
    # to decide visibility — without `name: { descriptions: :user }`
    # this is N+1 per description on the show page.
    scope :show_includes, -> { strict_loading.includes(show_includes_tree) }
    # Leaner than `show_includes_tree`: the page a visitor without an
    # account gets carries fewer links. It still covers what that
    # page reads -- `external_links` for the badges, and
    # `occurrence` with its observations, which
    # `NamingConsensus#multi_observation_occurrence?` asks about for
    # any observation belonging to one.
    scope :not_logged_in_show_includes, lambda {
      strict_loading.includes(
        { comments: Comment.index_includes_tree },
        { external_links: { external_site: { project: :user_group } } },
        { images: [:image_votes, :license, :user] },
        :location,
        { name: [{ synonym: :names }, { descriptions: :user },
                 :interests, :description] },
        { namings: Naming.index_includes_tree },
        { occurrence: :observations },
        { projects: :image },
        :thumb_image,
        :user
      )
    }
    scope :naming_includes, lambda {
      includes(
        { herbarium_records: [{ herbarium: :curators }, :user] },
        :location,
        :name,
        { namings: [{ name: { synonym: :names } }, :user, :observation,
                    { votes: [:observation, :user] }] },
        { species_lists: [:location, :projects, :user] },
        :user
      )
    }
    scope :edit_includes, lambda {
      strict_loading.includes(
        :collection_numbers,
        { external_links: { external_site: { project: :user_group } } },
        { herbarium_records: [{ herbarium: :curators }, :user] },
        { images: [:image_votes, :license, :projects, :user] },
        { interests: :user },
        :location,
        { name: { synonym: :names } },
        { occurrence: [:field_slip, :observations] },
        # Join tables for cascade preload. `observation_images: :image`
        # so `obs.images.delete(img)` doesn't lazy-load the image on
        # each loaded ObservationImage row.
        { observation_images: :image },
        :observation_collection_numbers,
        :observation_herbarium_records,
        { projects: [:admin_group, { user_group: :users }] },
        :rss_log,
        :sequences,
        { species_lists: [:projects, :user] },
        :thumb_image,
        :user
      )
    }
  end

  module ClassMethods
    # class methods here, `self` included

    # Boolean-mode operators, which a search term must not smuggle in.
    FULLTEXT_OPERATORS = /[+\-><()~*"@]/
    private_constant(:FULLTEXT_OPERATORS)

    # The two FULLTEXT indexes a pattern search reads, as
    # `AddFulltextIndexesForPatternSearch` created them.
    FULLTEXT_COLUMNS = {
      "`observations`.`where`" => nil,
      "`names`.`search_name`" => :name
    }.freeze
    private_constant(:FULLTEXT_COLUMNS)

    # True for any observation whose `where`, or whose Name's search_name,
    # matches one of `parts` -- the alternatives of one search term, which
    # `SearchParams` has already ORed together.
    #
    # Each column is asked separately, through its index. Asking both in
    # one `WHERE` would make MySQL evaluate MATCH row by row over the
    # whole join instead, which is the scan this replaced.
    def fulltext_in(parts)
      against = fulltext_against(parts)
      return Arel::Nodes::False.new if against.blank?

      conditions = FULLTEXT_COLUMNS.map do |column, join|
        arel_table[:id].in(fulltext_ids(column, join, against).arel)
      end
      conditions.reduce { |chain, cond| chain.or(cond) }
    end

    # One BOOLEAN MODE expression covering every alternative of a term.
    # A quoted phrase stays a phrase; a bare word matches as a prefix, so
    # "psilocy" still finds Psilocybe.
    def fulltext_against(parts)
      expressions = parts.filter_map do |part|
        words = part.to_s.gsub(FULLTEXT_OPERATORS, " ").squish
        next if words.blank?

        words.include?(" ") ? %("#{words}") : "#{words}*"
      end
      expressions.join(" ")
    end

    def fulltext_ids(column, join, against)
      scope = join ? unscoped.joins(join) : unscoped
      scope.where(fulltext_match(column, against)).select(:id)
    end

    # MySQL reads a FULLTEXT index only through MATCH ... AGAINST, which
    # has no Arel node -- the documented exception to
    # .claude/rules/no_raw_sql.md. `column` is one of FULLTEXT_COLUMNS, so
    # only the expression is bound.
    def fulltext_match(column, against)
      Arel.sql(
        sanitize_sql_array(
          ["MATCH(#{column}) AGAINST(? IN BOOLEAN MODE)", against]
        )
      )
    end

    # Given an array of observation IDs, return a hash mapping each
    # non-primary observation ID to its occurrence's primary observation
    # ID.  Used by Query::Modules::Results to substitute non-primary
    # observations with their primary representative.
    def parse_name_and_rank(val)
      return [val.text_name, val.rank] if val.is_a?(Name)

      name = Name.best_match(val)
      return [name.text_name, name.rank] if name

      [val, Name.guess_rank(val) || "Genus"]
    end

    def occurrence_condition(members, bool)
      condition = occurrence_member_condition(members)
      bool.to_s.to_boolean ? where(condition) : where.not(condition)
    end

    # The occurrence_id test is guarded so a NULL cannot make the negation
    # drop an Observation in no Occurrence.
    def occurrence_member_condition(members)
      in_occurrence = members.where.not(occurrence_id: nil).
                      select(:occurrence_id)
      Observation[:id].in(members.select(:id).arel).
        or(Observation[:occurrence_id].not_eq(nil).
           and(Observation[:occurrence_id].in(in_occurrence.arel)))
    end

    # Notes are YAML, which writes a field name bare even when it holds
    # a quote or a backslash, so the name needs escaping only for LIKE.
    def notes_field_presence_condition(field)
      Observation[:notes].matches("%:#{sanitize_sql_like(field.to_s)}:%")
    end

    # YAML stores an empty value as `:key: ''` and a nil one as `:key:`
    # ending its line, with or without a trailing space depending on the
    # libyaml version.
    def notes_field_filled_condition(field)
      empty = ":#{Regexp.escape(field.to_s)}: *(''|\"\")? *(\n|$)"
      notes_field_presence_condition(field).and(
        Arel::Nodes::NamedFunction.new(
          "REGEXP_LIKE", [Observation[:notes], Arel::Nodes.build_quoted(empty)]
        ).not
      )
    end

    def confidence_single_value(value)
      if value.zero?
        where(Observation[:vote_cache].eq(0))
      elsif value.positive?
        confidence_positive_single(value)
      else
        confidence_negative_single(value)
      end
    end

    def confidence_positive_single(value)
      next_lower = CONFIDENCE_LEVELS.select { |v| v < value }.max || 0.0
      where(Observation[:vote_cache].gt(next_lower).
            and(Observation[:vote_cache].lteq(value)))
    end

    def confidence_negative_single(value)
      next_higher = CONFIDENCE_LEVELS.select { |v| v > value }.min || 0.0
      where(Observation[:vote_cache].gteq(value).
            and(Observation[:vote_cache].lt(next_higher)))
    end

    def confidence_range(min_val, max_val)
      lower = confidence_lower_bound(min_val)
      upper = confidence_upper_bound(max_val)
      where(lower.and(upper))
    end

    def confidence_lower_bound(value)
      if value.zero?
        Observation[:vote_cache].gteq(0)
      elsif value.positive?
        next_lower = CONFIDENCE_LEVELS.select { |v| v < value }.max
        Observation[:vote_cache].gt(next_lower)
      else
        Observation[:vote_cache].gteq(value)
      end
    end

    def confidence_upper_bound(value)
      if value.zero?
        Observation[:vote_cache].lteq(0)
      elsif value.positive?
        Observation[:vote_cache].lteq(value)
      else
        next_higher = CONFIDENCE_LEVELS.select { |v| v > value }.min
        Observation[:vote_cache].lt(next_higher)
      end
    end

    # ----- helpers for the project_violations scope -----
    #
    # Each helper plucks the ids violating one constraint kind;
    # project_violation_ids merges the four id sets in Ruby rather
    # than one query with Relation#or, since Relation#or dedups
    # where clauses by comparing Arel nodes with ==, which is wrong
    # for structurally similar but semantically different predicates
    # (see project_target_location_violation_ids). Public so
    # Project#count_violations can take just the Set's size.
    def project_violation_ids(project)
      ids = Set.new
      ids.merge(project_date_violation_ids(project))
      ids.merge(project_bbox_violation_ids(project))
      ids.merge(project_target_name_violation_ids(project))
      ids.merge(project_target_location_violation_ids(project))
      ids
    end

    def project_date_violation_ids(project)
      start_date = project.start_date
      end_date = project.end_date
      return [] unless start_date || end_date

      project_date_violations(project.visible_observations,
                              start_date, end_date).ids
    end

    def project_date_violations(base, start_date, end_date)
      return base.where(Observation[:when].gt(end_date)) unless start_date
      return base.where(Observation[:when].lt(start_date)) unless end_date

      base.where(Observation[:when].gt(end_date)).
        or(base.where(Observation[:when].lt(start_date)))
    end

    def project_bbox_violation_ids(project)
      location = project.location
      return [] unless location

      base = project.visible_observations
      geoloc_outside_bbox_ids(base, location) +
        location_outside_bbox_ids(base, location) +
        no_geoloc_no_location_ids(base)
    end

    # Location#found_here? only trusts GPS when both lat and lng are
    # present -- match that here rather than keying off lat alone, so
    # a row with one of the two set (blocked at the model layer by
    # Observation#check_latitude/#check_longitude, but not something
    # the DB itself forbids) can't fall through every branch below
    # unclassified.
    def incomplete_or_missing_geoloc
      Observation[:lat].eq(nil).or(Observation[:lng].eq(nil))
    end

    def geoloc_outside_bbox_ids(base, location)
      base.where.not(incomplete_or_missing_geoloc).
        not_in_box(**location.bounding_box).ids
    end

    def location_outside_bbox_ids(base, location)
      base.where(incomplete_or_missing_geoloc).where.not(location_id: nil).
        left_joins(:location).
        merge(Location.not_in_box(**location.bounding_box)).ids
    end

    def no_geoloc_no_location_ids(base)
      base.where(incomplete_or_missing_geoloc).where(location_id: nil).ids
    end

    def project_target_name_violation_ids(project)
      return [] unless project.target_names_present?

      project.visible_observations.
        where.not(name_id: project.expanded_target_name_id_set.to_a).ids
    end

    # An observation passes the target-location check if its
    # Location's name matches a target location's name, or, lacking a
    # Location, its where text matches. A name-suffix match, not a
    # bounding box -- project_bbox_violation_ids covers that check.
    # An observation with a Location violates when that name doesn't
    # match; one without a Location violates when its where text
    # doesn't match. The two branches partition on location_id, so
    # concatenating their ids needs no dedup.
    def project_target_location_violation_ids(project)
      return [] unless project.target_locations_present?

      base = project.visible_observations
      with_location_violation_ids(base, project) +
        no_location_violation_ids(base, project)
    end

    def with_location_violation_ids(base, project)
      base.where.not(location_id: nil).left_joins(:location).
        where.not(project.location_suffix_conditions).ids
    end

    def no_location_violation_ids(base, project)
      base.where(location_id: nil).
        where.not(project.where_suffix_conditions).ids
    end

    # ----- helpers for the project_candidates/project_new_candidates
    # scopes -----

    def project_candidate_name_ids(project)
      return unless project.target_names.any?

      names(lookup: project.target_name_ids, include_synonyms: true,
            include_subtaxa: true).select(:id)
    end

    # `Observation[:id]`, not a bare `:id` -- after the `joins(:location)`
    # below, a plain `select(:id)` is ambiguous between
    # `observations.id` and `locations.id`.
    def project_candidate_location_ids(project)
      return unless project.target_locations.any?

      scope = joins(:location).where(project.location_suffix_conditions)
      scope = scope.merge(in_box(**project.location.bounding_box)) if
        project.location
      scope.select(Observation[:id])
    end

    def project_constrain_to_date_range(scope, project)
      start_date = project.start_date
      end_date = project.end_date
      return scope if start_date.nil? && end_date.nil?
      return scope.where(Observation[:when].lteq(end_date)) if start_date.nil?
      return scope.where(Observation[:when].gteq(start_date)) if end_date.nil?

      scope.where(Observation[:when].between(start_date..end_date))
    end

    def project_constrain_to_bbox(scope, project)
      location = project.location
      return scope if location.nil?

      box_kwargs = location.bounding_box
      m_box = Mappable::Box.new(**box_kwargs)
      return scope unless m_box.valid?

      scope.where(id: project_gps_in_box_ids(m_box)).
        or(scope.where(id: project_location_in_box_ids(box_kwargs)))
    end

    # The violations check reads GPS whether hidden or dubious, so the
    # candidate filter does too: gps_in_box's search-trust rule would
    # leave a hidden-GPS observation out of both branches.
    def project_gps_in_box_ids(box)
      where.not(incomplete_or_missing_geoloc).
        where(Observation[:lat].between(box.south..box.north).
              and(Observation[:lng].between(box.west..box.east))).
        select(:id)
    end

    def project_location_in_box_ids(box_kwargs)
      where(incomplete_or_missing_geoloc).joins(:location).
        merge(Location.in_box(**box_kwargs)).select(:id)
    end
  end
end
