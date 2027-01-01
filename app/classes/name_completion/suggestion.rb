# frozen_string_literal: true

# What Index Fungorum would put in a Name's ICN identifier, author and
# citation, set against what the user typed. Used by the Name form,
# which fills the blank fields and asks the user about the ones where the
# two differ.
#
#   suggestion = NameCompletion::Suggestion.new(name)
#   suggestion.fill_blanks
#   suggestion.conflicts # => [Conflict(field: :author, auto:, mine:)]
#   suggestion.apply(conflict)
#
# Suggests nothing if IF unreachable or has no one record for the name.
class NameCompletion::Suggestion
  FIELDS = [:icn_id, :author, :citation].freeze

  Conflict = Data.define(:field, :auto, :mine)

  # Sets one of FIELDS on a Name.
  def self.assign(name, field, value)
    if field == :author
      name.change_author(value)
    else
      name.public_send(:"#{field}=", value)
    end
  end

  def initialize(name, client: IndexFungorum::Client.new(timeout: 5))
    @name = name
    @client = client
  end

  def values
    @values ||= lookup
  end

  def fill_blanks
    FIELDS.each do |field|
      assign(field, values[field]) if current(field).blank? && values[field]
    end
  end

  def conflicts
    FIELDS.filter_map do |field|
      auto = values[field]
      mine = current(field)
      next if auto.blank? || mine.blank? || same?(field, auto, mine)
      next unless typed?(field)

      Conflict.new(field:, auto: auto.to_s, mine: mine.to_s)
    end
  end

  def apply(conflict)
    assign(conflict.field, values[conflict.field])
  end

  private

  def lookup
    return {} unless MO.complete_names
    return {} unless IndexFungorum::NameMatcher.applicable?(@name)

    record = IndexFungorum::NameMatcher.new(@name, client: @client,
                                                   loose: true).record
    if record
      values_from(record)
    else
      {}
    end
  rescue IndexFungorum::Error => e
    Rails.logger.warn("Index Fungorum lookup failed: #{e.message}")
    {}
  end

  def values_from(record)
    { icn_id: icn_id_for(record), author: record.author,
      citation: record.citation }.compact_blank
  end

  # An IF number already on another Name would fail validation.
  def icn_id_for(record)
    number = record.record_number
    number unless Name.where(icn_id: number).where.not(id: @name.id).exists?
  end

  # An edit asks only about the fields the user changed.
  def typed?(field)
    @name.new_record? || @name.attribute_changed?(field)
  end

  def current(field)
    @name.public_send(field)
  end

  def assign(field, value)
    self.class.assign(@name, field, value)
  end

  def same?(field, auto, mine)
    case field
    when :author then IndexFungorum::NameMatcher.same_author?(auto, mine)
    when :icn_id then auto.to_s == mine.to_s
    when :citation then same_citation?(auto, mine)
    end
  end

  # Accept a link the user added to IF's citation.
  def same_citation?(auto, mine)
    [mine.squish, without_links(mine)].include?(auto.squish)
  end

  # Keep the text of a Textile link; drop a bare URL.
  def without_links(citation)
    citation.gsub(%r{"([^"]+)":https?://\S+}, '\1').
      gsub(%r{https?://\S+}, "").squish
  end
end
