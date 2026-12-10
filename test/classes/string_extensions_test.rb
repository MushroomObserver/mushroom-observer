# frozen_string_literal: true

require("test_helper")

# test extensions to Ruby and Rails String Class
class StringExtensionsTest < UnitTestCase
  def test_dealphabetize
    # convert_base62_to_decimal
    assert_equal(0, "0".dealphabetize)
    assert_equal(42, "g".dealphabetize)
    assert_equal(123_456_789, "8M0kX".dealphabetize)

    # decimal_to_hex
    assert_equal(0, "0".dealphabetize("0123456789ABCDEF"))
    assert_equal(42, "2A".dealphabetize("0123456789ABCDEF"))
    assert_equal(123_456_789, "75BCD15".dealphabetize("0123456789ABCDEF"))

    assert_raises(RuntimeError) { "Z".dealphabetize("ABC") }
  end

  def test_to_boolean
    assert_equal(true, "true".to_boolean)
    assert_equal(true, "tabbouleh".to_boolean)
    assert_equal(false, "false".to_boolean)
    assert_equal(true, "1".to_boolean)
    assert_equal(false, "0".to_boolean)
  end

  def test_strip_textile_for_names
    assert_equal("Amanita Pers.",
                 "**__Amanita__** Pers.".strip_textile_for_names)
    assert_equal("Amanita", "Amanita".strip_textile_for_names)
  end

  # Restoring via the seed srand returns replays that seed's sequence
  # from the start, rather than resuming where Kernel.rand was --
  # Ruby doesn't expose that. It's still the right restore: a serial
  # run with a fixed --seed gets the same old_seed here every time, so
  # later tests relying on Kernel.rand stay reproducible run to run.
  # Reseeding with fresh entropy instead would not.
  def test_random_no_seed_string
    old_seed = srand(314_159)
    random_str = String.random(10)
    assert_equal("l83parchj1", random_str)
  ensure
    srand(old_seed)
  end

  def test_random_with_seed_string
    old_seed = srand(314_159)
    random_str = String.random(6, "mushroomobserver")
    assert_equal("ersovr", random_str)
  ensure
    srand(old_seed)
  end

  def test_rand_char
    old_seed = srand(314_159)
    random_char = "Superman".rand_char
    assert_equal("e", random_char)
  ensure
    srand(old_seed)
  end

  def test_string_truncate_html
    assert_equal("123", "123".truncate_html(5))
    assert_equal("12345", "12345".truncate_html(5))
    assert_equal("1234...", "123456".truncate_html(5))
    assert_equal("<i>1234...</i>", "<i>123456</i>".truncate_html(5))
    assert_equal("<i>12<b>3</b>4...</i>",
                 "<i>12<b>3</b>456</i>".truncate_html(5))
    assert_equal("<i>12<b>3<hr/></b>4...</i>",
                 "<i>12<b>3<hr/></b>456</i>".truncate_html(5))
    assert_equal("<i>12</i>3<b>4...</b>",
                 "<i>12</i>3<b>456</b>".truncate_html(5))
    assert_equal("malformatted", "malformatted<; HTML".truncate_html(20))
  end

  def test_strip_links
    html = 'A &amp; <a href="/x">B</a>'
    assert_equal("A &amp; B", html.strip_links)
    assert_not(html.strip_links.html_safe?)

    stripped = html.html_safe.strip_links # rubocop:disable Rails/OutputSafety
    assert_equal("A &amp; B", stripped)
    assert(stripped.html_safe?, "Safe HTML should stay safe")
  end

  def test_iconv
    assert_equal("áëìøũ", "áëìøũ".iconv("utf-8").encode("utf-8"))
    assert_equal("áëìøu", "áëìøũ".iconv("iso8859-1").encode("utf-8"))
    assert_equal("aeiou", "áëìøũ".iconv("ascii-8bit").encode("utf-8"))
    assert_equal("ενα", "ενα".iconv("utf-8").encode("utf-8"))
    assert_equal("???", "ενα".iconv("ascii-8bit").encode("utf-8"))
  end

  def test_character_asciiness
    assert("a".is_ascii_character?)
    assert_not("á".is_ascii_character?)
  end

  def test_levenshtein_distance
    assert_equal(3, "".levenshtein_distance_to("abc"))          # 3 add

    assert_equal(3, "abc".levenshtein_distance_to(""))          # 3 del

    assert_equal(3, "abc".levenshtein_distance_to("def"))       # 3 chg
    assert_equal(3, "çŚ©".levenshtein_distance_to("Äøµ"))
    assert_equal(1, "Agaricus campestris".
      levenshtein_distance_to("Agaricus campestras"))
    assert_equal(2, "Physcia".levenshtein_distance_to("Phycsia"))

    assert_in_delta(1.0000, "Physcia".percent_match("Physcia").round(4))
    assert_in_delta(0.0000, "freedom".percent_match("Physcia").round(4))
    assert_in_delta(0.7143, "Physcia".percent_match("Phycsia").round(4))
    assert_in_delta(0.8421, "Agaricis Campestras".
      percent_match("Agaricus campestris").round(4))
  end

  ### Test extensions used with Textile ###
  def test_tp_nodiv
    assert_equal("<p>a</p>", "a".tp_nodiv)
  end

  def test_fix_utf8
    str = +"foo \xC9\x2C bar"
    assert_false(str.valid_encoding?)
    assert_true(str.fix_utf8.valid_encoding?)
  end

  def test_small_author
    str = "<b><i>Abeliella xanthoconium</i></b> Lehman-Haupt nom. prov."
    # The space between the name and the author stays outside the
    # nowrap span -- a normal, breakable wrap point between the two,
    # rather than an unbreakable leading space inside the span (see
    # `small_author`'s comment for why that matters for line-wrapping
    # on narrow viewports).
    expected = "<b><i>Abeliella xanthoconium</i></b> " \
               '<small class="text-nowrap">Lehman-Haupt nom. prov.</small>'
    assert_equal(expected, str.dup.small_author)
  end

  def test_small_author_collapses_multiple_spaces_before_author
    str = "<b><i>Abeliella xanthoconium</i></b>  Lehman-Haupt nom. prov."
    expected = "<b><i>Abeliella xanthoconium</i></b>  " \
               '<small class="text-nowrap">Lehman-Haupt nom. prov.</small>'
    assert_equal(expected, str.dup.small_author)
  end

  def test_small_author_no_matching_tag
    str = "Plain text with no formatting"
    assert_equal(str, str.dup.small_author)
  end

  def test_small_author_tag_at_end_with_nothing_after
    str = "<b><i>Abeliella xanthoconium</i></b>"
    assert_equal(str, str.dup.small_author)
  end

  # "group" (and "clade"/"complex"/"gr."/"gp.") reads at full size,
  # outside <small>, since it isn't part of the author citation.
  def test_small_author_with_group_word
    str = "<b><i>Xylaria polymorpha</i></b> group Pers."
    expected = "<b><i>Xylaria polymorpha</i></b> group " \
               '<small class="text-nowrap">Pers.</small>'
    assert_equal(expected, str.dup.small_author)
  end

  # "gr."/"gp." have an optional trailing "." -- confirms the dot
  # stays with the qualifier, not stranded inside <small>.
  def test_small_author_with_dotted_group_abbreviation
    str = "<b><i>Xylaria polymorpha</i></b> gr. Pers."
    expected = "<b><i>Xylaria polymorpha</i></b> gr. " \
               '<small class="text-nowrap">Pers.</small>'
    assert_equal(expected, str.dup.small_author)

    str = "<b><i>Xylaria polymorpha</i></b> gp. Pers."
    expected = "<b><i>Xylaria polymorpha</i></b> gp. " \
               '<small class="text-nowrap">Pers.</small>'
    assert_equal(expected, str.dup.small_author)
  end

  def test_strip_html
    assert_equal("plain text", "<b>plain</b> <i>text</i>".strip_html)
    assert_equal("text", "<!-- a comment -->text".strip_html)
    assert_equal("no tags here", "no tags here".strip_html)
  end

  # A single gsub pass over each pattern can leave a dangerous
  # substring behind when removing one match exposes a new one that
  # wasn't contiguous in the original string (CodeQL: incomplete
  # multi-character sanitization) -- strip_html must loop until
  # nothing more matches.
  def test_strip_html_reconstituted_comment
    assert_equal("", "<!<script>-- -->".strip_html)
  end

  def test_html_to_ascii
    assert_equal("text", "<!-- a comment -->text".html_to_ascii)
    assert_equal("", "<!<script>-- -->".html_to_ascii)
  end
end
