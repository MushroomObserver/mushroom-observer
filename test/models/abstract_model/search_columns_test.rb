# frozen_string_literal: true

require("test_helper")

# An exclusion term coalesces the column it tests, so a row whose column
# is NULL stays in the results instead of being dropped by the exclusion.
class AbstractModel::SearchColumnsTest < UnitTestCase
  def setup
    super
    @obs = observations(:coprinus_comatus_obs)
  end

  # NULL NOT LIKE '%x%' is NULL, not true, so an uncoalesced exclusion
  # discards every row whose column is NULL.
  def test_excluded_term_keeps_a_row_whose_column_is_null
    @obs.update_column(:where, nil)

    assert_includes(where_has("-zzzznomatch").to_a, @obs)
  end

  # A concatenation is NULL as soon as one of its columns is, so the
  # coalesce has to sit outside the whole expression.
  def test_excluded_term_keeps_a_row_whose_concatenation_is_null
    @obs.update_column(:where, nil)

    assert_includes(concatenated("-zzzznomatch").to_a, @obs)
  end

  def test_excluded_term_still_drops_a_matching_row
    @obs.update_column(:where, "Glendale, California")

    assert_not_includes(where_has("-California").to_a, @obs)
    assert_includes(where_has("-Oregon").to_a, @obs)
  end

  private

  def where_has(phrase)
    Observation.search_columns(Observation[:where], phrase)
  end

  def concatenated(phrase)
    Observation.joins(:name).
      search_columns(Observation[:where] + Name[:search_name], phrase)
  end
end
