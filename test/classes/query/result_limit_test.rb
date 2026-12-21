# frozen_string_literal: true

require("test_helper")

class Query::ResultLimitTest < UnitTestCase
  def test_a_limit_fetches_only_that_many
    all_ids = new_query.result_ids
    assert_operator(all_ids.size, :>, 2, "Test needs more than 2 results")

    query = new_query
    sql = capture_sql { @results = query.results(limit: 2) }

    assert_equal(all_ids.first(2), @results.map(&:id))
    assert(sql.any? { |s| s.include?("LIMIT 2") },
           "the limit should reach the database")
  end

  def test_a_limit_trims_ids_already_fetched
    query = new_query
    all_ids = query.result_ids

    sql = capture_sql { @ids = query.result_ids(limit: 2) }

    assert_equal(all_ids.first(2), @ids)
    assert_empty(sql, "ids already fetched need no query")
  end

  def test_a_limit_keeps_letter_order
    query = new_query
    query.need_letters = true
    letter_ordered = new_query.tap { |q| q.need_letters = true }.result_ids

    assert_equal(letter_ordered.first(2), query.result_ids(limit: 2))
  end

  private

  def new_query
    Query.lookup(:Observation, by_users: rolf, order_by: :name)
  end

  def capture_sql(&block)
    sql = []
    callback = lambda do |*, payload|
      sql << payload[:sql] unless payload[:name] == "SCHEMA"
    end
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record",
                                            &block)
    sql
  end
end
