# frozen_string_literal: true

# One Index Fungorum name record, read from the XML of NameSearch or
# NameByKey, with its fields in the forms MO stores.
class IndexFungorum::Record
  # Ranks IF's NameByKey response has a `<Rank>_x0020_name` field for;
  # (a subset of MO's ranks)
  # Highest rank first. NameByKey supplies these; NameSearch does not.
  CLASSIFICATION_RANKS = %w[
    Kingdom Phylum Subphylum Class Subclass Order Family
  ].freeze

  # Record numbers signifying typifications, rather than the name's main record
  # https://www.indexfungorum.org/Resources.asp
  TYPIFICATION_NUMBERS = [
    590_000..599_999, 690_000..699_999, 10_000_000..10_999_999
  ].freeze

  def initialize(node)
    @node = node
  end

  def record_number
    field("RECORD_x0020_NUMBER")&.to_i
  end

  def text_name
    field("NAME_x0020_OF_x0020_FUNGUS")&.squish
  end

  def author
    field("AUTHORS")&.squish
  end

  def status
    field("NAME_x0020_STATUS")
  end

  def orthographic_variant?
    status == "Orthographic variant"
  end

  def legitimate?
    status == "Legitimate"
  end

  # Is ithe record a later isonym?
  def isonym?
    field("STS_x0020_FLAG") == "i"
  end

  # Is the record a typification rather than the name per se
  def typification?
    field("STS_x0020_FLAG") == "t" ||
      TYPIFICATION_NUMBERS.any? { |numbers| numbers.cover?(record_number) }
  end

  # Is this IF's current name?
  def current?
    field("CURRENT_x0020_NAME_x0020_RECORD_x0020_NUMBER")&.to_i ==
      record_number
  end

  # IF's "year of publication", not "year on publication".
  def year
    field("YEAR_x0020_OF_x0020_PUBLICATION")
  end

  # MO's citation form, e.g.
  #   "Encycl. Méth. Bot. (Paris) 1(1): 111":https://... (1783)
  # The link, when IF has one, goes to the protologue.
  def citation
    return nil unless (publication = publication_reference)

    url = protologue_url
    publication = "\"#{publication}\":#{url}" if url
    if year
      "#{publication} (#{year})"
    else
      publication
    end
  end

  # [[rank, name], ...] from Kingdom down to Family, leaving out what IF
  # leaves unplaced and anything MO would not accept at that rank.
  def classification_lines
    CLASSIFICATION_RANKS.filter_map do |rank|
      name = field("#{rank}_x0020_name")
      [rank, name] if NameCompletion::Classification.classifiable?(rank, name)
    end
  end

  private

  def field(tag)
    @node.at_xpath(tag)&.text.presence
  end

  def publication_reference
    abbreviation = field("pubIMIAbbr")&.
                   then { |abbr| Nokogiri::HTML.fragment(abbr).text.squish }
    return nil if abbreviation.blank?

    reference = abbreviation
    location = field("pubIMIAbbrLoc")
    reference += " (#{location})" if location
    reference + volume_and_page
  end

  def volume_and_page
    volume = field("VOLUME")
    part = field("PART")
    page = field("PAGE")
    str = +""
    str << " #{volume}" if volume
    str << "(#{part})" if volume && part
    str << ": #{page}" if page
    str
  end

  def protologue_url
    # IF keeps the protologue link in the CORRECTION field.
    url = field("CORRECTION")
    url if url&.match?(%r{\Ahttps?://\S+\z})
  end
end
