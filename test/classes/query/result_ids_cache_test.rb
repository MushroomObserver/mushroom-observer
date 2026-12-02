# frozen_string_literal: true

require("test_helper")

# A pattern search's result ids are cached, so paging through one set of
# results and repeating the same search cost one scan rather than one
# each.
class Query::ResultIdsCacheTest < UnitTestCase
  TOKEN = "Zzzuniquetoken"

  def setup
    super
    @obs = observations(:coprinus_comatus_obs)
  end

  def test_pattern_results_come_from_the_cache
    with_memory_cache do
      @obs.update_column(:where, "#{TOKEN} Woods")

      assert_equal([@obs.id], pattern_ids(TOKEN))

      # Without the cache this search would now answer with nothing.
      @obs.update_column(:where, nil)

      assert_equal([@obs.id], pattern_ids(TOKEN),
                   "a repeat pattern search should reuse the cached ids")
    end
  end

  def test_a_different_pattern_is_cached_separately
    with_memory_cache do
      @obs.update_column(:where, "#{TOKEN} Woods")

      assert_equal([@obs.id], pattern_ids(TOKEN))
      assert_empty(pattern_ids("#{TOKEN}nomatch"))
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
    with_memory_cache do
      @obs.update_column(:where, "#{TOKEN} Woods")
      query = Query.lookup(:Observation, pattern: TOKEN)
      query.need_letters = true

      assert_nil(query.send(:result_ids_cache_key),
                 "`ids_by_letter` fills `@letters` as a side effect")
    end
  end

  private

  def by_user_ids(user_id)
    Query.lookup(:Observation, by_users: user_id).result_ids
  end

  def pattern_ids(phrase)
    Query.lookup(:Observation, pattern: phrase).result_ids
  end

  def with_memory_cache
    was = Rails.cache
    Rails.cache = ActiveSupport::Cache::MemoryStore.new
    yield
  ensure
    Rails.cache = was
  end
end
