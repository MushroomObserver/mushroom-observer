# frozen_string_literal: true

require("test_helper")

# Contract tests for the FilterCaption Phlex view.
#
# Covers 14 caption-shape branches:
# empty / plain / boolean / array / lookup / italicized-lookup /
# confidence / type-tags / subquery / grouped / target / truncation /
# many-params.
module Views::Layouts
  class Header::IndexBar::FilterCaptionTest < ComponentTestCase
    def test_empty_query_renders_all_label
      html = render_for(Query.lookup_and_save(:Observation))

      # No params (after stripping :order_by) → both truncated and
      # full collapses render `:all.ti` directly, no <b>/<span> tree.
      assert_html(html, "#caption-truncated", text: :all.ti)
      assert_html(html, "#caption-full", text: :all.ti)
    end

    # Regression: a blank-valued param (e.g. an empty search field
    # submitted as `pattern: ""`) must not count as a filter --
    # `filters_present?` has to strip blanks the same way
    # `render_params_joined` does, or an effectively-unfiltered query
    # renders the index bar while the caption body itself has nothing
    # to show.
    def test_blank_valued_param_does_not_count_as_filter
      query = Query.lookup_and_save(:Observation, pattern: "")

      assert_not(
        Views::Layouts::Header::IndexBar::FilterCaption.filters_present?(query)
      )

      html = render_for(query)

      assert_html(html, "#caption-truncated", text: :all.ti)
    end

    def test_pattern_param_renders_label_and_value
      html = render_for(Query.lookup_and_save(:Name, pattern: "Coprinus"))

      assert_html(html, "#filters", text: "Coprinus")
      assert_html(html, "#caption-truncated b", text: "Coprinus")
      assert_html(html, "#caption-truncated span",
                  text: :query_pattern.l)
    end

    def test_boolean_param_renders_label_only_no_b_tag
      html = render_for(Query.lookup_and_save(:Observation, has_images: true))

      # Boolean true → just `<span>label</span>`, no `<b>value</b>`.
      assert_html(html, "#caption-truncated span",
                  text: :query_has_images.l)
      assert_no_html(html, "#caption-truncated b")
    end

    def test_type_tags_param_localizes_via_helper
      html = render_for(
        Query.lookup_and_save(:RssLog,
                              type: "observation species_list")
      )

      # `type_tags_to_label` joins localized labels with ", ".
      assert_html(
        html, "#caption-truncated b",
        text: "#{:observations.ti}, #{:species_lists.ti}"
      )
    end

    # Query::Comments has its own, unrelated `:types` attr (comment
    # target model). Colliding with RssLog's `:types` by bare key name
    # alone would run this through RssLog's tag vocabulary and
    # silently blank any tag RssLog doesn't share, like
    # `location_description` -- must fall through to the generic
    # array-join branch instead.
    def test_comments_types_param_does_not_use_rss_log_tag_vocabulary
      html = render_for(
        Query.lookup_and_save(:Comment, types: [:location_description])
      )

      assert_html(html, "#caption-truncated b",
                  text: "location_description")
    end

    def test_single_name_lookup_renders_italicized_inside_b
      # Names query: `names` is a grouped param wrapping the
      # `lookup:` lookup key. `:lookup` is in PARAM_LOOKUPS AND
      # ITALICIZE_LOOKUP_KEYS, so the resolved name renders inside
      # `<b><i>…</i></b>`.
      query = Query.lookup_and_save(
        :Name, names: { lookup: [names(:coprinus_comatus).id] }
      )

      html = render_for(query)

      assert_html(html, "#caption-truncated b i",
                  text: names(:coprinus_comatus).text_name)
    end

    # `name_has` matches either a Name id or a substring of the
    # observation's Name#text_name (Sequence.name_has), so it's NOT in
    # PARAM_LOOKUPS/ITALICIZE_LOOKUP_KEYS -- a substring like "Galerin"
    # has no single Name for Lookup::Names to resolve, so the caption
    # shows the typed value itself rather than an (often blank)
    # lookup result.
    def test_sequence_name_has_renders_raw_value_not_lookup
      query = Query.lookup_and_save(:Sequence, name_has: "Galerin")

      html = render_for(query)

      assert_html(html, "#caption-truncated b", text: "Galerin")
      assert_no_html(html, "#caption-truncated b i")
    end

    def test_many_lookups_emit_truncation_marker
      ids = Name.where(rank: "Species").limit(5).pluck(:id)
      query = Query.lookup_and_save(:Name, names: { lookup: ids })

      html = render_for(query)

      # The first 3 (CAPTION_TRUNCATE) names are joined then ", ..."
      # is appended in the truncated collapse.
      assert_html(html, "#caption-truncated b i",
                  text: ", ...")
      # The full collapse joins all 5 without truncation.
      assert_html(html, "#caption-full b i")
    end

    def test_user_lookup_does_not_italicize
      query = Query.lookup_and_save(
        :Observation, by_users: [users(:rolf).id]
      )

      html = render_for(query)

      # `:by_users` is in PARAM_LOOKUPS but NOT in
      # ITALICIZE_LOOKUP_KEYS — value renders inside `<b>` without
      # `<i>` wrapping.
      assert_html(html, "#caption-truncated b",
                  text: users(:rolf).legal_name)
      assert_no_html(html, "#caption-truncated b i")
    end

    # `editable_by_user` is a User-typed query attr -- without it in
    # PARAM_LOOKUPS, the caption falls through to the raw-value
    # formatter and prints the user id ("editable_by_user: 1") instead
    # of the user's title.
    def test_editable_by_user_renders_user_title_not_id
      user = users(:rolf)
      query = Query.lookup_and_save(:SpeciesList, editable_by_user: user.id)

      html = render_for(query)

      assert_html(html, "#caption-truncated b",
                  text: user.unique_text_name)
    end

    # `needs_naming` is a presence flag, not a User id -- it renders
    # as a bare label, not a lookup.
    def test_needs_naming_renders_bare_label
      query = Query.lookup_and_save(:Observation, needs_naming: true)

      html = render_for(query)

      assert_html(html, "#caption-truncated span",
                  text: :query_needs_naming.l)
    end

    def test_project_lookup_does_not_italicize
      project = projects(:bolete_project)
      query = Query.lookup_and_save(:Observation, projects: [project.id])

      html = render_for(query)

      assert_html(html, "#caption-truncated b", text: project.title)
      assert_no_html(html, "#caption-truncated b i")
    end

    def test_confidence_single_value_renders_as_label
      html = render_for(Query.lookup_and_save(:Observation,
                                              confidence: [2.0]))

      assert_html(html, "#caption-truncated b",
                  text: Vote.confidence_string(2.0))
    end

    def test_confidence_range_joins_two_labels
      html = render_for(Query.lookup_and_save(:Observation,
                                              confidence: [-1.0, 2.0]))

      assert_html(
        html, "#caption-truncated b",
        text: "#{Vote.confidence_string(-1.0)} – #{Vote.confidence_string(2.0)}"
      )
    end

    def test_grouped_param_renders_label_then_nested_params
      # `:names` with a multi-key Hash val triggers `render_grouped_params`
      # → `render_nested_params` (the non-target path).
      query = Query.lookup_and_save(
        :Name,
        names: { lookup: [names(:coprinus_comatus).id],
                 include_synonyms: true }
      )

      html = render_for(query)

      assert_html(html, "#filters", text: :query_names.l)
      assert_html(html, "#filters", text: :query_include_synonyms.l)
    end

    def test_target_grouped_param_renders_lookup_via_titles
      obs = observations(:detailed_unknown_obs)
      query = Query.lookup_and_save(
        :Comment, target: { type: "Observation", id: obs.id }
      )

      html = render_for(query)

      # `:target` triggers `lookup_comment_target_val` and renders
      # the resolved title in a single `<span>` (not the nested
      # iteration path).
      assert_html(html, "#filters", text: :query_target.l)
    end

    def test_identify_filter_grouped_param_renders_type_label
      query = Query.lookup_and_save(
        :Observation, identify_filter: { type: "region", term: "California" }
      )

      html = render_for(query)

      # `:identify_filter` triggers `render_identify_filter_val`,
      # which labels the value with the selected type's own
      # query_param label (`:query_region`) instead of the generic
      # "Identify filter: Type: region, Term: ..." nested breakdown.
      assert_html(html, "#filters", text: :query_region.l)
      assert_html(html, "#filters", text: "California")
      assert_no_html(html, "#filters", text: :query_identify_filter.l)
    end

    def test_subquery_wraps_nested_params_in_brackets
      query = Query.lookup_and_save(
        :Name, description_query: { by_users: users(:rolf) }
      )

      html = render_for(query)

      # `*_query` keys go through `render_subquery` which wraps the
      # nested params in `[ … ]` spans.
      assert_html(html, "#filters", text: "[")
      assert_html(html, "#filters", text: "]")
      assert_html(html, "#filters", text: :query_description_query.l)
    end

    def test_multiple_params_render_each_with_its_own_b_or_span
      query = Query.lookup_and_save(:Observation,
                                    pattern: "Foo",
                                    by_users: [users(:rolf).id],
                                    has_images: true)

      html = render_for(query)

      # `assert_html` only checks the FIRST element matching the
      # selector, so collapse the assertion onto the wider `#filters`
      # container that contains all three param renderings.
      assert_html(html, "#filters", text: "Foo")
      assert_html(html, "#filters", text: users(:rolf).legal_name)
      assert_html(html, "#filters", text: :query_has_images.l)
    end

    def test_array_value_param_not_in_lookups_uses_join
      # `id_in_set` isn't in PARAM_LOOKUPS, so its Array value goes
      # through `param_val_itself` → `join_array_val`. With ≤
      # CAPTION_TRUNCATE ids the values join with ", " and no
      # truncation marker.
      query = Query.lookup_and_save(:Observation, id_in_set: [1, 2, 3])

      html = render_for(query)

      assert_html(html, "#caption-truncated b", text: "1, 2, 3")
    end

    def test_array_value_param_above_truncate_adds_ellipsis
      # With > CAPTION_TRUNCATE (3) ids, the truncated form joins
      # the first 3 and appends ", ...".
      query = Query.lookup_and_save(
        :Observation, id_in_set: [1, 2, 3, 4, 5]
      )

      html = render_for(query)

      assert_html(html, "#caption-truncated b",
                  text: "1, 2, 3, ...")
      # The full collapse joins all 5 with no truncation marker.
      assert_html(html, "#caption-full b",
                  text: "1, 2, 3, 4, 5")
    end

    def test_long_lookup_string_gets_character_truncated
      # When the joined lookup string exceeds 100 chars,
      # `truncate_joined_string` takes the character-truncation
      # branch (`[0...97] + "..."`) rather than the ", ..."
      # ellipsis branch.
      ids = Name.where("LENGTH(text_name) > 25").
            limit(3).pluck(:id)
      skip("Need 3 names with long text names") unless ids.length == 3
      query = Query.lookup_and_save(:Name, names: { lookup: ids })

      html = render_for(query)

      truncated = Nokogiri::HTML(html).at_css(
        "#caption-truncated b i"
      )&.text
      skip("setup didn't produce a >100-char join") unless
        truncated && truncated.length > 90
      assert(truncated.end_with?("..."),
             "expected character-truncated string to end with '...'")
    end

    # --- Stable structural pinning ----------------------------------

    def test_outer_filters_div_carries_stimulus_attrs
      query = Query.lookup_and_save(:Observation, pattern: "Foo")

      html = render_for(query)

      # The stimulus controller + query data attrs are what the
      # filter-caption controller binds to — pin them.
      assert_html(html,
                  "#filters[data-controller='filter-caption']" \
                  "[data-query-record='#{query.record.id}']")
    end

    def test_collapses_carry_filter_caption_targets
      query = Query.lookup_and_save(:Observation, pattern: "Foo")

      html = render_for(query)

      assert_html(html,
                  "#caption-truncated[data-filter-caption-target=" \
                  "'truncated']")
      assert_html(html,
                  "#caption-full[data-filter-caption-target='full']")
    end

    def test_toggle_buttons_carry_stimulus_actions
      query = Query.lookup_and_save(:Observation, pattern: "Foo")

      html = render_for(query)

      assert_html(html,
                  "#caption-truncated button" \
                  "[data-action='filter-caption#showFull']")
      assert_html(html,
                  "#caption-full button" \
                  "[data-action='filter-caption#showTruncated']")
    end

    def test_toggle_buttons_have_accessible_titles
      query = Query.lookup_and_save(:Observation, pattern: "Foo")

      html = render_for(query)

      assert_html(html,
                  "#caption-truncated button" \
                  "[title='#{:filter_caption_expand.l}']")
      assert_html(html,
                  "#caption-full button" \
                  "[title='#{:filter_caption_collapse.l}']")
    end

    # `Query::Interests#by_users` is forced to the viewer, not read
    # from a URL param -- captioning it would print "By users: you"
    # on every load, so `MODEL_HIDDEN_PARAMS` drops it for the
    # Interest model.
    def test_interests_by_users_param_hidden_from_caption
      query = Query.lookup_and_save(:Interest, by_users: [users(:rolf).id])

      assert_not(
        Views::Layouts::Header::IndexBar::FilterCaption.filters_present?(query)
      )

      html = render_for(query)

      assert_html(html, "#caption-truncated", text: :all.ti)
    end

    # A filter on the same Interest query still renders -- only
    # `by_users` is hidden, not the whole query.
    def test_interests_types_param_still_renders_despite_hidden_by_users
      query = Query.lookup_and_save(
        :Interest, by_users: [users(:rolf).id], types: [:observation]
      )

      assert(
        Views::Layouts::Header::IndexBar::FilterCaption.filters_present?(query)
      )

      html = render_for(query)

      assert_no_html(html, "#caption-truncated", text: :all.ti)
    end

    def test_result_count_heads_the_caption_line
      html = render_for(Query.lookup_and_save(:Name, pattern: "Coprinus"),
                        result_count: 602)

      assert_equal(:pagination_num_results.l(count: 602),
                   count_text(html, "#caption-truncated"))
      assert_equal(:pagination_num_results.l(count: 602),
                   count_text(html, "#caption-full"))
      assert_html(html, "#caption-truncated b", text: "Coprinus")
    end

    # A count of one takes the singular key: "1 result", not
    # "1 results". Compared whole -- the plural contains the
    # singular as a substring, so a substring check would pass
    # either way.
    def test_single_result_count_reads_singular
      html = render_for(Query.lookup_and_save(:Name, pattern: "Coprinus"),
                        result_count: 1)

      assert_equal(:pagination_num_results_one.l(count: 1),
                   count_text(html, "#caption-truncated"))
    end

    # Zero keeps the plural, and says so rather than going blank.
    def test_zero_result_count_reads_plural
      html = render_for(Query.lookup_and_save(:Name, pattern: "Coprinus"),
                        result_count: 0)

      assert_equal(:pagination_num_results.l(count: 0),
                   count_text(html, "#caption-truncated"))
    end

    def test_no_result_count_renders_no_count_element
      html = render_for(Query.lookup_and_save(:Name, pattern: "Coprinus"))

      assert_no_html(html, ".result-count")
    end

    private

    def count_text(html, caption_id)
      Nokogiri::HTML(html).
        at_css("#{caption_id} .result-count")&.text
    end

    def render_for(query, result_count: nil)
      render(
        Views::Layouts::
        Header::IndexBar::FilterCaption.new(
          query: query, result_count: result_count
        )
      )
    end
  end
end
