# frozen_string_literal: true

# Loose comparisons between ways of writing a person's name, for
# suggesting which Participant a collector string means.
module Participant::NameMatch
  NEAR_SURNAME = 0.8
  MIN_SURNAME = 4
  # Shorter keys ("njw", "dhw") are initials, which only match as typed.
  MIN_KEY = 6
  # Placeholders for a missing name, never a person.
  STOP_KEYS = %w[unknown anonymous none unidentified].freeze
  # A bare given name ("Ellen") names no one in particular.
  GIVEN_NAME = /\A[[:upper:]][[:lower:]]+\z/
  # Marks copied into collector text from iNat and field slips.
  DECORATION = %r{\(\s*inat\s*\)|\A\s*(?:w/|with)\s+|@}i

  module_function

  def words(text) = text.to_s.downcase.scan(/[[:alpha:]]+/)

  # "@ Keara_Giannotti (iNat)" => "Keara Giannotti"
  def clean(text)
    text.to_s.gsub(DECORATION, " ").tr("_", " ").squish
  end

  # "@Keara-Giannotti (iNat)", "keara_giannotti" and "Keara Giannotti"
  # all => "kearagiannotti". Digits stay: "eileen680" is a login, not
  # someone named "Eileen".
  def key(text)
    I18n.transliterate(clean(text)).downcase.gsub(/[^a-z0-9]/, "")
  end

  def surname(text) = words(without_handle(text)).last.to_s

  # "George Hungerford (GeorgeHungerford)" => "GeorgeHungerford"
  def handle_in(text)
    text = text.to_s.strip
    return Regexp.last_match(1) if text =~ /\((@?[\w.-]+)\)\s*\z/
    return text.delete_prefix("@") if text.match?(/\A@?[\w.-]+\z/)

    nil
  end

  def without_handle(text) = text.to_s.sub(/\s*\(.*\)\s*\z/, "")

  # "D. Smullen" and "Dorothy C. Smullen": the same surname, and each
  # given name either spelled out or as its initial.
  def same_person?(one, two)
    one, two = [one, two].map { |text| words(without_handle(text)) }
    return false unless one.size > 1 && two.size > 1 && one.last == two.last

    givens_agree?(one[...-1], two[...-1])
  end

  # "A. Karwowski" and "Andrew Karwowsk" may be one person; "A.
  # Karwowski" and "Beth Karwowski" are not. A name with no given name
  # rules nothing out.
  def givens_compatible?(one, two)
    one, two = [one, two].map { |text| words(without_handle(text)) }
    return true if one.size < 2 || two.size < 2

    givens_agree?(one[...-1], two[...-1])
  end

  def givens_agree?(one, two)
    fewer, more = [one, two].sort_by(&:size)
    fewer.zip(more).all? { |a, b| a.start_with?(b) || b.start_with?(a) }
  end

  # Surnames spelled nearly alike ("Karwowski", "Karwowsk").
  def similar?(one, two)
    one = surname(one)
    two = surname(two)
    return false if one.size < MIN_SURNAME || two.size < MIN_SURNAME

    one == two || one.percent_match(two) >= NEAR_SURNAME
  end
end
