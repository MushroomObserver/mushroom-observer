# frozen_string_literal: true

require("test_helper")

# A pattern search's result ids are cached, so paging through one set of
# results and repeating the same search cost one scan rather than one
# each.
#
# Caching is asserted by counting the MATCH queries a search issues
# rather than by changing data between searches: a FULLTEXT index does
# not see a row until its transaction commits, so these tests search
# only committed fixture data.
class Query::ResultIdsCacheTest < UnitTestCase
  def setup
    super
    @obs = observations(:coprinus_comatus_obs)
  end

  def test_a_repeated_pattern_search_does_not_query_again
    with_memory_cache do
      first = count_match_queries { pattern_ids("Coprinus") }
      second = count_match_queries { pattern_ids("Coprinus") }

      assert_operator(first, :>, 0, "the first search should query")
      assert_equal(0, second, "the repeat should come from the cache")
    end
  end

  def test_the_cached_ids_are_the_same_ids
    with_memory_cache do
      first = pattern_ids("Coprinus")

      assert_includes(first, @obs.id)
      assert_equal(first, pattern_ids("Coprinus"))
    end
  end

  def test_a_different_pattern_is_cached_separately
    with_memory_cache do
      pattern_ids("Coprinus")

      assert_operator(count_match_queries { pattern_ids("Glendale") }, :>, 0,
                      "a different phrase should not read the first's cache")
    end
  end

  def test_queries_without_a_pattern_are_not_cached
    with_memory_cache do
      owner = @obs.user_id

      assert_includes(by_user_ids(owner), @obs.id)

      @obs.update_column(:user_id, users(:zero_user).id)

      assert_not_includes(by_user_ids(owner), @obs.id,
                          "only pattern searches should be cached")
    end
  end

  def test_letter_paginated_queries_are_not_cached
    query = Query.lookup(:Observation, pattern: "Coprinus")
    query.need_letters = true

    assert_nil(query.send(:result_ids_cache_key),
               "`ids_by_letter` fills `@letters` as a side effect")
  end

  private

  def pattern_ids(phrase)
    Query.lookup(:Observation, pattern: phrase).result_ids
  end

  def by_user_ids(user_id)
    Query.lookup(:Observation, by_users: user_id).result_ids
  end

  def count_match_queries
    count = 0
    sub = ActiveSupport::Notifications.subscribe("sql.active_record") do |*a|
      payload = ActiveSupport::Notifications::Event.new(*a).payload
      count += 1 if payload[:sql].to_s.include?("MATCH(")
    end
    yield
    count
  ensure
    ActiveSupport::Notifications.unsubscribe(sub)
  end

  def with_memory_cache
    was = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    yield
  ensure
    Rails.cache = was
  end
end
