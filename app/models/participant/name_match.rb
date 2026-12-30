# frozen_string_literal: true

# Loose comparisons between ways of writing a person's name, for
# suggesting which Participant a collector string means.
module Participant::NameMatch
  NEAR_SURNAME = 0.8
  MIN_SURNAME = 4

  module_function

  def words(text) = text.to_s.downcase.scan(/[[:alpha:]]+/)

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
