# frozen_string_literal: true

require("test_helper")

class IndexFungorum::ClassificationNamesTest < UnitTestCase
  CLASSIFICATION = "Kingdom: _Fungi_\r\nOrder: _Zzyxales_\r\n" \
                   "Suborder: _Zzyxineae_"

  def create_missing
    IndexFungorum::ClassificationNames.new(CLASSIFICATION).create_missing
  end

  def test_creates_names_mo_lacks
    assert_not(Name.exists?(text_name: "Zzyxineae"),
               "Fixtures should lack the test suborder")

    created = create_missing
    suborder = Name.find_by(text_name: "Zzyxineae")

    assert_includes(created, suborder, "The suborder should be created")
    assert_equal("Suborder", suborder.rank, "Wrong rank")
    assert_equal(User.admin, suborder.user,
                 "The new Name should be credited to the admin")
    assert_equal("Kingdom: _Fungi_\r\nOrder: _Zzyxales_",
                 suborder.classification,
                 "The new Name should carry the ranks above it")
    assert(Name.exists?(text_name: "Zzyxales", rank: "Order"),
           "The order should be created too")
  end

  def test_existing_names_are_kept
    create_missing

    assert_empty(create_missing,
                 "Names MO already has should not be created again")
  end
end
