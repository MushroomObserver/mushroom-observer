# frozen_string_literal: true

# Fills a Name's blank ICN identifier, author and citation from its Index
# Fungorum record, and its classification when MO has none. It does not
# replace a value that is already there.
#
#   result = IndexFungorum::NameCompleter.new(name).complete
#   result.outcome    # => :filled, :unchanged, :not_found, :ambiguous,
#                     #    :failed or :skipped
#   result.candidates # => the IF records it could not choose between
#   result.note       # => why, for :ambiguous and :failed
#
# It fills a Name only when one IF record fits. Anything less certain is
# left blank and reported as :ambiguous.
class IndexFungorum::NameCompleter
  Result = Data.define(:outcome, :candidates, :note)

  def self.applicable?(name)
    IndexFungorum::NameMatcher.applicable?(name) &&
      [name.icn_id, name.author, name.citation, name.classification].
        any?(&:blank?)
  end

  def initialize(name, client: IndexFungorum::Client.new)
    @name = name
    @client = client
  end

  def complete
    return result(outcome: :skipped) unless self.class.applicable?(@name)

    matcher = IndexFungorum::NameMatcher.new(@name, client: @client)
    @record = matcher.record
    return unmatched(matcher) unless @record
    return icn_id_in_use if icn_id_holder

    fill
  end

  private

  def result(outcome:, candidates: [], note: nil)
    Result.new(outcome:, candidates:, note:)
  end

  def unmatched(matcher)
    result(outcome: matcher.outcome, candidates: matcher.candidates,
           note: matcher.note)
  end

  def icn_id_holder
    # Another Name already has this IF number
    return nil if @name.icn_id.present?

    @icn_id_holder ||= Name.where(icn_id: @record.record_number).
                       where.not(id: @name.id).first
  end

  def icn_id_in_use
    result(
      outcome: :ambiguous, candidates: [@record],
      note: "Index Fungorum ##{@record.record_number} is already on " \
            "Name ##{icn_id_holder.id} (#{icn_id_holder.search_name})"
    )
  end

  def fill
    assign_blank_fields
    saving = @name.changed?
    return failed if saving && !save_changes

    classified = apply_classification.present?
    result(outcome: saving || classified ? :filled : :unchanged)
  end

  def assign_blank_fields
    @name.icn_id = @record.record_number if @name.icn_id.blank?
    @name.change_author(@record.author) if @name.author.blank? &&
                                           @record.author.present?
    @name.citation = @record.citation if @name.citation.blank?
  end

  def save_changes
    @name.skip_notify = true
    @name.save_with_log(User.admin, :log_name_updated)
  end

  def failed
    result(outcome: :failed,
           note: @name.errors.full_messages.join("; ").presence)
  end

  # Classification lives on the genus for names below it, and the genus
  # passes it down to its subtaxa.
  def apply_classification
    target = classification_target
    return nil if target.nil? || target.classification.present?
    return nil unless (str = classification_for(target.rank))

    target.change_classification(str)
    str
  end

  def classification_target
    return @name.accepted_genus&.reload if @name.below_genus?

    @name.reload
  end

  def classification_for(rank)
    floor = [Name.ranks[:Genus], Name.ranks[rank]].max
    lines = @record.classification_lines.
            select { |line_rank, _| Name.ranks[line_rank] > floor }
    return nil if lines.empty?

    str = lines.map { |line_rank, name| "#{line_rank}: _#{name}_" }.
          unshift("Domain: _Eukarya_").join("\r\n")
    Name.validate_classification(rank, str)
  rescue RuntimeError
    nil
  end
end
