# frozen_string_literal: true

require("test_helper")

# Observation.pattern reads the FULLTEXT indexes on
# `observations`.`where` and `names`.`search_name`.
#
# These tests search only fixture data, which is committed before the
# test transaction opens. InnoDB adds a row to a FULLTEXT index when its
# transaction commits, so MATCH cannot see a row this test created --
# any new search test needs a fixture, not a record built in the test.
class Observation::PatternScopeTest < UnitTestCase
  def setup
    super
    # where: "Glendale, California", name: Coprinus comatus
    @obs = observations(:coprinus_comatus_obs)
  end

  def test_matches_on_where
    assert_includes(Observation.pattern("Glendale").to_a, @obs)
  end

  def test_matches_on_the_names_search_name
    assert_includes(Observation.pattern("Coprinus").to_a, @obs)
  end

  # Nothing binds a term to a column: each may be satisfied by either.
  def test_two_terms_may_match_different_columns
    assert_includes(Observation.pattern("Coprinus Glendale").to_a, @obs)
  end

  def test_matches_a_word_prefix
    assert_includes(Observation.pattern("comat").to_a, @obs,
                    "a bare term should match as a word prefix")
  end

  # The tradeoff FULLTEXT buys: whole words and prefixes, not substrings.
  def test_does_not_match_mid_word
    assert_not_includes(Observation.pattern("omatu").to_a, @obs,
                        "an infix should no longer match")
  end

  def test_quoted_phrase_matches_adjacent_words
    assert_includes(Observation.pattern('"Glendale, California"').to_a, @obs)
    assert_not_includes(Observation.pattern('"California Glendale"').to_a,
                        @obs, "a phrase should require that word order")
  end

  def test_excluded_term_removes_a_match
    assert_includes(Observation.pattern("Coprinus").to_a, @obs)
    assert_not_includes(Observation.pattern("Coprinus -Glendale").to_a, @obs)
  end

  def test_alternatives_are_ored
    found = Observation.pattern("Glendale OR zzzznomatch").to_a

    assert_includes(found, @obs)
  end

  # Boolean-mode operators in a search term must not reach MySQL.
  def test_operators_in_the_phrase_are_harmless
    assert_empty(Observation.pattern("+-*()~<>@").to_a)
  end

  def test_blank_phrase_matches_everything
    assert_equal(Observation.count, Observation.pattern("").count)
  end
end
