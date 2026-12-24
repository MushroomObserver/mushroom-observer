# frozen_string_literal: true

# Synonymize a new Name with existing MO names using MB's synonymy:
# - MB accepts the new Name, and it is newer than an MO synonym:
#   deprecate the synonym in its favor, with a Comment citing the new
#   Name's protologue.
# - MB accepts an MO synonym: deprecate the new Name in its favor.
# Edits are credited to the admin user.
#
#   NameCompletion::SynonymResolver.new(
#     name:, record: if_record, mycobank: mb_record
#   ).resolve # => the Names deprecated
class NameCompletion::SynonymResolver
  # MB can list many synonyms; each unidentified one costs an IF request.
  LOOKUP_LIMIT = 25

  def initialize(name:, record:, mycobank:,
                 client: IndexFungorum::Client.new)
    @name = name
    @record = record
    @mycobank = mycobank
    @client = client
  end

  def resolve
    return [] unless (current = @mycobank&.current_name_nr)

    if current == @record.record_number
      deprecate_older_synonyms
    else
      deprecate_new_name(current)
    end
  end

  private

  def admin
    @admin ||= User.admin
  end

  def deprecate_older_synonyms
    synonyms = @mycobank.synonyms.first(LOOKUP_LIMIT)
    synonyms.filter_map do |number, mb_year|
      synonym = mo_name(number)
      next unless synonym &&
                  newer?(year_of(@record, @mycobank.year),
                         year_of(if_record(number), mb_year))

      synonym if deprecated_in_favor?(synonym, @name, comment: true)
    end
  end

  def deprecate_new_name(current)
    accepted = mo_name(current)
    return [] unless accepted && deprecated_in_favor?(@name, accepted)

    [@name]
  end

  def newer?(this_year, that_year)
    this_year && that_year && this_year.to_i > that_year.to_i
  end

  # IF's year of publication, else MB's.
  def year_of(if_record, mb_year)
    if_record&.year || mb_year
  end

  # The MO Name for an MB number: by IF identifier, else by name.
  def mo_name(number)
    others = Name.where.not(id: @name.id)
    others.find_by(icn_id: number) || mo_name_by_text(others, number)
  end

  def mo_name_by_text(others, number)
    return nil unless (record = if_record(number))

    text_name = record.text_name.to_s.sub(" subgen. ", " subg. ")
    candidates = others.where(text_name:).to_a
    same = candidates.select do |name|
      IndexFungorum::NameMatcher.same_author?(name.author, record.author)
    end
    pick = same.one? ? same : candidates
    pick.first if pick.one?
  end

  def if_record(number)
    @if_records ||= {}
    return @if_records[number] if @if_records.key?(number)

    @if_records[number] = @client.name_by_key(number)
  end

  # MO's deprecate steps, as on the Deprecate Name page.
  def deprecated_in_favor?(name, preferred, comment: false)
    name.reload
    preferred.reload
    return false if name.locked || preferred.locked
    return false if settled?(name, preferred)

    name.merge_synonyms(preferred)
    approve(preferred, name)
    name.change_deprecated(true)
    name.save_with_log(admin, :log_name_deprecated,
                       other: preferred.real_search_name)
    post_comment(name, preferred) if comment
    true
  end

  def settled?(name, preferred)
    name.deprecated && !preferred.deprecated &&
      name.synonym_id.present? && name.synonym_id == preferred.synonym_id
  end

  def approve(preferred, name)
    return unless preferred.deprecated

    preferred.change_deprecated(false)
    preferred.save_with_log(admin, :log_name_approved,
                            other: name.real_search_name)
  end

  def post_comment(name, preferred)
    comment = Comment.new(target: name,
                          summary: :name_deprecate_comment_summary.l,
                          comment: protologue(preferred))
    comment.current_user = admin
    comment.save!
  end

  def protologue(preferred)
    @mycobank.bibliography || preferred.citation.presence ||
      @record.citation
  end
end
