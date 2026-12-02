# frozen_string_literal: true

# Phlex view that renders the filter-caption HTML for the index-bar.
# Wired up via `Views::FullPageBase#add_query_filters(query)`, which
# `capture { render(FilterCaption.new(...)) }`s the HTML (Phlex's
# `render` emits to the buffer rather than returning a string) and
# stashes it in `content_for(:filters)` so the layout's `IndexBar`
# can yield it on index actions.
module Views::Layouts
  class Header::IndexBar::FilterCaption < Views::Base
    # `type` param sentinels (no plural form) — use `:all` / `:none`
    # directly. The `none` sentinel arises when the controller
    # sanitizes invalid type tags down to `"none"`.
    SENTINEL_TYPE_TAGS = { "all" => :all, "none" => :none }.freeze

    # The following params store IDs; the captions are more legible
    # if they print a relevant "name" or "title" of the record.
    # This indexes which `Lookup::<class>` to use.
    PARAM_LOOKUPS = {
      external_sites: :ExternalSites,
      field_slips: :FieldSlips,
      herbaria: :Herbaria,
      locations: :Locations,
      within_locations: :Locations,
      names: :Names,
      clade: :Names,
      look_alikes: :Names,
      related_taxa: :Names,
      any_name: :Names,
      name_proposed: :Names,
      this_name: :Names,
      other_names: :Names,
      projects: :Projects,
      project_lists: :ProjectSpeciesLists,
      species_lists: :SpeciesLists,
      by_users: :Users,
      for_user: :Users,
      by_author: :Users,
      by_editor: :Users,
      collectors: :Users,
      members: :Users,
      # User-typed too — without this the caption fell through to
      # the raw-value path and printed the user id
      # ("editable_by_user: 1") instead of the proper title
      # ("editable_by_user: Nathan Wilson (nathan)").
      editable_by_user: :Users
    }.freeze
    # The captions with these sub-params make more sense without keys:
    CAPTION_IGNORE_KEYS = [:lookup, :id].freeze
    # Max number of values to display if truncated:
    CAPTION_TRUNCATE = 3
    # Lookup keys whose joined string is italicized inside the `<b>`
    # tag (Latin / taxonomic names).
    ITALICIZE_LOOKUP_KEYS = [:names, :look_alikes,
                             :related_taxa, :any_name, :name_proposed,
                             :this_name, :other_names].freeze

    # Params forced server-side rather than chosen by the viewer,
    # keyed by model -- captioning them would just repeat "by users:
    # you" on every load. `Query::Interests#by_users` is forced to the
    # current user's id (Interests are private), not read from a URL
    # param.
    MODEL_HIDDEN_PARAMS = { Interest => [:by_users] }.freeze

    prop :query, ::Query
    # The result total, shown at the head of the caption line. Nil on
    # a page that captions a query without paginating one.
    prop :result_count, _Nilable(Integer), default: nil

    # Whether `query` has any filter params to caption, beyond the
    # sort order -- used by `Views::FullPageBase#add_query_filters` to
    # decide whether to render the index bar.
    def self.filters_present?(query)
      caption_params(query).present?
    end

    def self.caption_params(query)
      hidden = MODEL_HIDDEN_PARAMS[query.model] || []
      query.params.except(:order_by, *hidden).compact_blank
    end

    def view_template
      div(id: "filters", class: "position-relative pr-5",
          data: {
            controller: "filter-caption",
            query_params: @query.params.to_json,
            query_record: @query.record.id,
            query_alph: @query.record.id.alphabetize
          }) do
        render_collapse(truncate: true, expanded: true,
                        id: "caption-truncated", target: "truncated")
        render_collapse(truncate: false, expanded: false,
                        id: "caption-full", target: "full")
      end
    end

    private

    def render_collapse(truncate:, expanded:, id:, target:)
      Collapsible(id: id, expanded: expanded,
                  data: { filter_caption_target: target }) do
        render_toggle_button(truncate: truncate)
        render_caption_params(truncate: truncate)
      end
    end

    def render_toggle_button(truncate:)
      action = truncate ? "showFull" : "showTruncated"
      direction = truncate ? "down" : "up"
      Button(
        variant: :link,
        class: "top-right toggle",
        title: if truncate
                 :filter_caption_expand.l
               else
                 :filter_caption_collapse.l
               end,
        data: { filter_caption_target: action,
                action: "filter-caption##{action}",
                tooltip_target: "tip" }
      ) do
        # aria-hidden as a string — Phlex 2 renders boolean `true`
        # as an empty-string attr, not "true".
        Icon(
          type: :"chevron_#{direction}",
          aria: { hidden: "true" }
        )
      end
    end

    def render_caption_params(truncate:)
      div(class: "small") do
        render_result_count(truncate: truncate)
        render_caption_param_text(truncate: truncate)
      end
    end

    # Wrapped the way the params beside it are: inline in the
    # truncated caption, one block per line in the expanded one.
    def render_result_count(truncate:)
      return if @result_count.blank?

      send(truncate ? :span : :div,
           class: "text-muted result-count") do
        plain(:pagination_num_results.t(count: @result_count))
      end
      plain(" · ") if truncate
    end

    def render_caption_param_text(truncate:)
      if self.class.filters_present?(@query)
        wrap_tag = truncate ? :span : :div
        render_params_joined(self.class.caption_params(@query),
                             truncate: truncate, wrap_tag: wrap_tag)
      else
        plain(:all.ti)
      end
    end

    def render_params_joined(params_hash, truncate:, wrap_tag:)
      items = params_hash.except(:order_by).compact_blank
      if truncate
        render_truncated_items(items, wrap_tag: wrap_tag)
      else
        render_all_items(items, wrap_tag: wrap_tag)
      end
    end

    def render_truncated_items(items, wrap_tag:)
      visible = items.first(CAPTION_TRUNCATE)
      visible.each_with_index do |(key, val), idx|
        render_one_param(key, val, truncate: true, wrap_tag: wrap_tag)
        plain(", ") if idx < visible.length - 1
      end
      plain("…") if items.length > CAPTION_TRUNCATE
    end

    def render_all_items(items, wrap_tag:)
      joiner = wrap_tag == :span ? ", " : ""
      items.each_with_index do |(key, val), idx|
        render_one_param(key, val, truncate: false, wrap_tag: wrap_tag)
        plain(joiner) if joiner.present? && idx < items.length - 1
      end
    end

    # Each param could be a boolean, a value, a set of values, a
    # nested key/val Hash, or a subquery.
    def render_one_param(key, val, truncate:, wrap_tag:)
      send(wrap_tag) do
        if key.to_s.include?("_query")
          render_subquery(key, val, truncate: truncate)
        elsif val.is_a?(Hash)
          render_grouped_params(key, val, truncate: truncate)
        else
          render_plain_param(key, val, truncate: truncate)
        end
      end
    end

    # Subquery: `label: [ <nested params> ]` with span wrappers.
    def render_subquery(label, hash, truncate:)
      span do
        plain(query_param_label(label))
        plain(": [ ")
      end
      render_params_joined(hash, truncate: truncate, wrap_tag: :span)
      span { plain(" ] ") }
    end

    # Nested params on one line separated by comma. The `:target` key
    # gets a Lookup-driven single-string val; `:identify_filter` gets
    # its own type-labeled val (see `render_identify_filter_val`) --
    # both rather than the generic nested key/val iteration.
    def render_grouped_params(label, hash, truncate:)
      compact = hash.compact_blank
      return if compact.empty?

      case label
      when :target
        span { append_colon(query_param_label(label)) }
        span { plain(lookup_comment_target_val(hash).to_s) }
      when :identify_filter
        render_identify_filter_val(hash)
      else
        span { append_colon(query_param_label(label)) }
        render_nested_params(compact, truncate: truncate, parent: label)
      end
    end

    def render_nested_params(compact, truncate:, parent: nil)
      compact.each_with_index do |(key, val), idx|
        render_plain_param(key, val, truncate: truncate, parent: parent)
        span { plain(", ") } if idx < compact.size - 1
      end
    end

    # `identify_filter`'s `type` (clade/region) picks which existing
    # query_param label describes `term`, so this reads "Region:
    # California, USA" instead of exposing the internal type/term
    # hash shape ("Identify filter: Type: region, Term: ...").
    def render_identify_filter_val(hash)
      type, term = hash.values_at(:type, :term)
      return if type.blank? || term.blank?

      span { append_colon(query_param_label(type.to_sym)) }
      b { plain(term) }
    end

    def render_plain_param(key, val, truncate:, parent: nil)
      label = query_param_label(key)
      if val == true
        span { plain(label) }
      else
        span { append_colon(label) } unless CAPTION_IGNORE_KEYS.include?(key)
        b do
          render_lookup_text_val(key, val, truncate: truncate,
                                           parent: parent)
        end
      end
    end

    # Emits the value inside `<b>`. Italicizes when the resolved
    # `lookup_key` is in ITALICIZE_LOOKUP_KEYS (taxonomic names render
    # in italic). A `:lookup` key nested under some other grouped
    # param (e.g. `locations: {lookup: ..., include_sub_locations:
    # ...}`) resolves `lookup_key` to `parent` instead of `:lookup`
    # itself, since `:lookup` carries no information about which
    # model it looks up.
    def render_lookup_text_val(key, val, truncate:, parent: nil)
      lookup_key = key == :lookup && parent ? parent : key
      if key == :confidence
        plain(confidence_val_as_label(val))
      elsif !PARAM_LOOKUPS.key?(lookup_key)
        plain(param_val_itself(key, val, truncate: truncate))
      elsif ITALICIZE_LOOKUP_KEYS.include?(lookup_key)
        i { plain(filter_lookup_strings(key, lookup_key, truncate:)) }
      else
        plain(filter_lookup_strings(key, lookup_key, truncate:))
      end
    end

    # --- pure-string helpers (no HTML emission) -------------------

    # Tries to get a proper name for the comment target.
    def lookup_comment_target_val(hash)
      type, id = hash.values_at(:type, :id)
      return unless type && id

      lookup = "Lookup::#{type.pluralize}".constantize
      lookup.new(id).titles.first
    end

    # `Query::Observations` normalizes scalar `confidence: 2.0` into
    # the array form (`[2.0]`) at validation time, so the array
    # branch is always taken; no scalar fallback needed.
    def confidence_val_as_label(val)
      val.map { |v| Vote.confidence_string(v.to_f) }.join(" – ")
    end

    # `:types` isn't unique to RssLog -- Query::Comments has its own,
    # unrelated `:types` attr (comment target model). Gate on model,
    # not just the key name, or a Comments query's `:types` renders
    # through RssLog's tag vocabulary and silently drops any Comment
    # type tag RssLog doesn't share (`location_description`, etc).
    def param_val_itself(key, val, truncate:)
      if key == :types && @query.model == RssLog
        type_tags_to_label(val)
      elsif val.is_a?(Array)
        join_array_val(val, truncate: truncate)
      else
        val
      end
    end

    def join_array_val(val, truncate:)
      values = truncate ? val.first(CAPTION_TRUNCATE) : val
      string = values.join(", ")
      string += ", ..." if truncate && val.length > CAPTION_TRUNCATE
      string
    end

    # The max number of named items is hardcoded to 3. `Array(...)` --
    # a singular record-backed attr (e.g. look_alikes) stores a bare
    # id, not a 1-element Array; `.first(n)` below needs an Array
    # either way. `lookup_key` (defaults to `param`) picks the
    # PARAM_LOOKUPS/subclass -- see render_lookup_text_val.
    def filter_lookup_strings(param, lookup_key = param, truncate:)
      ids = Array(@query.params.deep_find(param))
      lookups = truncate ? ids.first(CAPTION_TRUNCATE) : ids
      subclass = PARAM_LOOKUPS[lookup_key]
      lookup = "Lookup::#{subclass}".constantize
      # Use `uniq` to de-dupe while keeping a joinable Array.
      joined_vals =
        lookup.new(lookups, include_misspellings: false).titles.uniq.join(", ")
      return joined_vals unless truncate

      truncate_joined_string(joined_vals, ids)
    end

    def truncate_joined_string(joined_vals, ids)
      if joined_vals.length > 100
        "#{joined_vals[0...97]}..."
      elsif ids.length > CAPTION_TRUNCATE
        "#{joined_vals}, ..."
      else
        joined_vals
      end
    end

    # `types` param (Array, each entry possibly space-separated --
    # see `RssLog.normalize_type_tags`) → localized labels joined by
    # ", ". `SENTINEL_TYPE_TAGS` covers `"all"` / `"none"` (which have
    # no plural); everything else goes through `tag.pluralize.to_sym.ti`.
    def type_tags_to_label(val)
      ::RssLog.normalize_type_tags(val).map do |tag|
        (SENTINEL_TYPE_TAGS[tag] || tag.pluralize.to_sym).ti
      end.join(", ")
    end
  end
end
