# frozen_string_literal: true

# What Index Fungorum would put in an unsaved Name's ICN identifier,
# author and citation, set against what the user typed. Used by the
# Name form, which fills the blank fields and asks the user about the
# ones where the two differ.
#
#   suggestion = IndexFungorum::NameSuggestion.new(name)
#   suggestion.fill_blanks
#   suggestion.conflicts # => [Conflict(field: :author, auto:, mine:)]
#   suggestion.apply(conflict)
#
# Suggests nothing if IF unreachable or has no one record for the name.
class IndexFungorum::NameSuggestion
  FIELDS = [:icn_id, :author, :citation].freeze

  Conflict = Data.define(:field, :auto, :mine)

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

      Conflict.new(field:, auto: auto.to_s, mine: mine.to_s)
    end
  end

  def apply(conflict)
    assign(conflict.field, values[conflict.field])
  end

  private

  def lookup
    return {} unless MO.complete_names_from_index_fungorum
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

  def current(field)
    @name.public_send(field)
  end

  def assign(field, value)
    if field == :author
      @name.change_author(value)
    else
      @name.public_send(:"#{field}=", value)
    end
  end

  def same?(field, auto, mine)
    case field
    when :author then IndexFungorum::NameMatcher.same_author?(auto, mine)
    when :icn_id then auto.to_s == mine.to_s
    else auto.to_s.squish == mine.to_s.squish
    end
  end
end
