# frozen_string_literal: true

# Finds the one Index Fungorum record a Name stands for.
#
#   matcher = IndexFungorum::NameMatcher.new(name)
#   matcher.record     # => IndexFungorum::Record, or nil
#   matcher.outcome    # => :found, :not_found or :ambiguous
#   matcher.candidates # => the records it could not choose between
#   matcher.note       # => why, for :ambiguous
#
# The Name's ICN identifier, then its author, then current and
# legitimate names narrow the choice. With `loose: true` a typed
# identifier or author that fits no record is set aside and the name
# alone decides, so that a form can show the user what Index Fungorum
# has instead of what they typed.
class IndexFungorum::NameMatcher
  attr_reader :outcome, :candidates, :note

  # IF holds published names only.
  def self.applicable?(name)
    # A sensu Name stands for someone's use of a published name, so IF's
    # record for that name does not describe it.
    name.registrable? && !name.author.to_s.match?(/\bsensu\b/i)
  end

  # IF abbreviates subgenus as "subgen." where MO writes "subg.".
  def self.index_fungorum_spelling(text_name)
    text_name.sub(" subg. ", " subgen. ")
  end

  def self.same_author?(one, other)
    normalize_author(one) == normalize_author(other)
  end

  def self.normalize_author(author)
    author.to_s.unicode_normalize(:nfc).gsub(/\s+/, "")
  end

  def initialize(name, client: IndexFungorum::Client.new, loose: false)
    @name = name
    @client = client
    @loose = loose
    @candidates = []
  end

  def record
    return @record if defined?(@record)

    @record = find
  end

  private

  def find
    if @name.icn_id.present?
      record = record_by_icn_id
      return found(record) if record
      return not_found unless @loose
    end

    choice = choose(exact_matches)
    choice && found(@client.name_by_key(choice.record_number) || choice)
  end

  def text_name
    @text_name ||= self.class.index_fungorum_spelling(@name.text_name)
  end

  def record_by_icn_id
    record = @client.name_by_key(@name.icn_id)
    record if record&.text_name == text_name
  end

  def exact_matches
    @client.name_search(text_name).select do |rec|
      # Typifications and isonyms restate a name record.
      rec.text_name == text_name && !rec.typification? && !rec.isonym?
    end
  end

  def choose(matches)
    pool = matches.reject(&:orthographic_variant?)
    return not_found if pool.empty?

    if @name.author.present?
      by_author = choose_by_author(pool)
      return by_author if by_author || !@loose
    end
    return pool.first if pool.one?

    choose_by_status(pool)
  end

  def choose_by_author(pool)
    same = pool.select do |rec|
      self.class.same_author?(rec.author, @name.author)
    end
    return same.first if same.one?

    ambiguous(pool, "no single Index Fungorum record has author " \
                    "#{@name.author}")
  end

  def choose_by_status(pool)
    current = pool.select(&:current?)
    # Only an accepted MO Name can be assumed to mean IF's accepted one.
    return current.first if !@name.deprecated && current.one?

    legitimate = pool.select(&:legitimate?)
    return legitimate.first if legitimate.one?

    ambiguous(pool, "#{pool.size} Index Fungorum records have this name")
  end

  def found(record)
    @outcome = :found
    @candidates = []
    @note = nil
    record
  end

  def not_found
    @outcome = :not_found
    nil
  end

  def ambiguous(candidates, note)
    @outcome = :ambiguous
    @candidates = candidates
    @note = note
    nil
  end
end
