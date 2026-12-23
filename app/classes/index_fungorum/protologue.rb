# frozen_string_literal: true

# A Name's protologue as a Reference line, and its place first among a
# Description's References.
#
#   protologue = IndexFungorum::Protologue.new(
#     record: if_record, mycobank: mb_record, citation: name.citation
#   )
#   protologue.reference # => "Lamarck, ... 1(1):1-344 https://... " \
#                        #    "(**Protologue**)"
#   protologue.merge(description.refs) # => refs with it first
class IndexFungorum::Protologue
  MARKER = "(**Protologue**)"
  # matches what MO's Textile renderer treats as a link,
  # finds bare URLs and the URL half of "text":url
  URL = %r{\b[a-z]{2,10}://[^\s<>"]+}i

  def initialize(record:, mycobank:, citation:)
    @record = record
    @mycobank = mycobank
    @citation = citation
  end

  def reference
    @reference ||= join_reference(base, [@record.protologue_url])
  end

  def merge(refs)
    return refs if reference.blank?

    # References are one per line.
    same, others = refs.to_s.split(/\r?\n/).
                   partition { |line| same_work?(line) }
    marked, rest = others.partition { |line| line.match?(/protologue/i) }
    # Any other protologue line follows this one.
    [combined(same), *marked, *rest].join(line_break(refs))
  end

  private

  def line_break(refs)
    if refs.to_s.include?("\r\n")
      "\r\n"
    else
      "\n"
    end
  end

  # MB's full reference to the work, else the Name's citation.
  def base
    @mycobank&.bibliography || @citation.presence
  end

  def join_reference(text, links)
    return nil unless text

    extra = links.compact.uniq - links_in(text)
    [text, *extra, MARKER].join(" ")
  end

  def links_in(text)
    text.to_s.scan(URL).map { |url| strip_trailing_punctuation(url) }
  end

  # Anchored at the start of the reversed link, so it runs once.
  def strip_trailing_punctuation(url)
    url.reverse.sub(%r{\A[^\w/]+}, "").reverse
  end

  # Keeps the existing lines' links.
  def combined(lines)
    return reference if lines.empty?

    links = links_in(reference) + lines.flat_map { |line| links_in(line) }
    join_reference(base, links)
  end

  # A line citing the protologue: its year, and the journal's
  # full or abbreviated title.
  def same_work?(line)
    return false unless year && line.include?(year)

    text = normalize(line)
    journals.any? { |journal| text.include?(normalize(journal)) }
  end

  def year
    @year ||= @record.year || @mycobank&.bibliography_year
  end

  def journals
    @journals ||= [@record.journal_abbreviation, *@record.journal_titles,
                   @mycobank&.bibliography_journal].compact_blank
  end

  def normalize(text)
    " #{text.downcase.gsub(/[^\p{L}\p{N}]+/, " ").squish} "
  end
end
