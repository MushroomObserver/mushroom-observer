# frozen_string_literal: true

# One Index Fungorum name record, read from the XML of NameSearch or
# NameByKey, with its fields in the forms MO stores.
class IndexFungorum::Record
  # Highest rank first. NameByKey supplies these; NameSearch does not.
  CLASSIFICATION_RANKS = %w[
    Kingdom Phylum Subphylum Class Subclass Order Family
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

  # IF treats this record as the accepted name, not a synonym of another.
  def current?
    field("CURRENT_x0020_NAME_x0020_RECORD_x0020_NUMBER")&.to_i ==
      record_number
  end

  # MO's citation form, e.g.
  #   "Encycl. Méth. Bot. (Paris) 1(1): 111":https://... (1783)
  # The link, when IF has one, goes to the protologue.
  def citation
    return nil unless (publication = publication_reference)

    year = field("YEAR_x0020_OF_x0020_PUBLICATION")
    url = protologue_url
    publication = "\"#{publication}\":#{url}" if url
    year ? "#{publication} (#{year})" : publication
  end

  # [[rank, name], ...] from Kingdom down to Family, leaving out what IF
  # leaves unplaced and anything MO would not accept at that rank.
  def classification_lines
    CLASSIFICATION_RANKS.filter_map do |rank|
      name = field("#{rank}_x0020_name")
      [rank, name] if classifiable?(rank, name)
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

  # IF keeps the protologue link in the CORRECTION field.
  def protologue_url
    url = field("CORRECTION")
    url if url&.match?(%r{\Ahttps?://\S+\z})
  end

  # Kingdom names have no telltale ending, so only their form is checked.
  def classifiable?(rank, name)
    return false unless name&.match?(/\A[A-Z][a-z]+\z/)

    rank == "Kingdom" || Name.guess_rank(name) == rank
  end
end
