# frozen_string_literal: true

require("test_helper")

class Participant::NameMatchTest < UnitTestCase
  def match = Participant::NameMatch

  def test_same_person
    assert(match.same_person?("D. Smullen", "Dorothy C. Smullen"))
    assert(match.same_person?("George Hungerford (gh)", "G. Hungerford"))
    assert_not(match.same_person?("D. Smullen", "Ed Smullen"))
    assert_not(match.same_person?("Smullen", "Dorothy Smullen"))
  end

  def test_givens_compatible
    name = Participant::NameMatch
    assert(name.givens_compatible?("A. Karwowski", "Andrew Karwowsk"))
    assert(name.givens_compatible?("Karwowski", "Beth Karwowski"))
    assert_not(name.givens_compatible?("A. Karwowski", "Beth Karwowski"))
  end

  def test_key_keeps_digits
    assert_equal("eileen680", Participant::NameMatch.key("@eileen_680"))
    assert_equal("the3foragers", Participant::NameMatch.key("THE 3 FORAGERS"))
  end

  def test_clean_and_key
    assert_equal("Keara Giannotti",
                 match.clean("@ Keara_Giannotti (iNat)"))
    assert_equal("Karen Giannotti", match.clean("w/ Karen Giannotti"))
    assert_equal("kearagiannotti", match.key("@Keara-Giannotti (iNat)"))
    assert_equal("kearagiannotti", match.key("keara_giannotti"))
    assert_equal("zoe", match.key("Zoë"))
  end

  def test_similar_surnames
    assert(match.similar?("A Karwowski", "Andrew Karwowsk"))
    assert_not(match.similar?("A Karwowski", "A Kowalski"))
    assert_not(match.similar?("Al Li", "Al Lu"))
  end

  def test_handle_in
    assert_equal("akarwowski", match.handle_in("Andrew (akarwowski)"))
    assert_equal("tcorio", match.handle_in("@tcorio"))
    assert_nil(match.handle_in("Tim Corio"))
  end
end
