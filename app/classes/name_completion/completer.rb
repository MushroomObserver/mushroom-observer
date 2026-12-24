# frozen_string_literal: true

# Fill a Name's blank ICN identifier, author and citation from its Index
# Fungorum record, and its classification from MycoBank when
# MB has the same record, else from Index Fungorum.
# Does not replace existing value.
# With resolve_synonyms, deprecate it or its MO synonyms as MB's synonymy
# says.
#
#   result = NameCompletion::Completer.new(name).complete
#   result.outcome    # => :filled, :unchanged, :not_found, :ambiguous,
#                     #    :failed or :skipped
#   result.candidates # => the IF records it could not choose between
#   result.note       # => why, for :ambiguous and :failed
#
# Fill a Name from Index Fungorum if one IF record fits.
# Else leave it blank and report as :ambiguous.
class NameCompletion::Completer
  Result = Data.define(:outcome, :candidates, :note)

  def initialize(name, client: IndexFungorum::Client.new,
                 mycobank: Mycobank::Client.from_credentials,
                 resolve_synonyms: true)
    @name = name
    @resolve_synonyms = resolve_synonyms
    @client = client
    @mycobank = mycobank
  end

  def self.applicable?(name)
    IndexFungorum::NameMatcher.applicable?(name) &&
      [name.icn_id, name.author, name.citation, name.classification].
        any?(&:blank?)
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
    resolved = @resolve_synonyms && resolve_synonyms.any?
    if saving || classified || resolved
      result(outcome: :filled)
    else
      result(outcome: :unchanged)
    end
  end

  def assign_blank_fields
    @name.icn_id = @record.record_number if @name.icn_id.blank?
    @name.change_author(@record.author) if @name.author.blank? &&
                                           @record.author.present?
    @name.citation = @record.citation if @name.citation.blank?
  end

  def save_changes
    @name.skip_notify = true
    @name.skip_completion = true
    @name.save_with_log(User.admin, :log_name_updated)
  end

  def failed
    result(outcome: :failed,
           note: @name.errors.full_messages.join("; ").presence)
  end

  def apply_classification
    return nil unless (target = classification_target)

    if target.classification.present?
      create_classification_names(target.classification)
      return nil
    end
    return nil unless (str = classification_for(target.rank))

    # A genus passes its classification down to its subtaxa.
    target.change_classification(str)
    create_classification_names(str)
    str
  end

  def create_classification_names(classification)
    NameCompletion::ClassificationNames.new(classification).create_missing
  end

  def classification_target
    # Classification lives on the genus for names below it.
    return @name.accepted_genus&.reload if @name.below_genus?

    @name.reload
  end

  def classification_for(rank)
    floor = [Name.ranks[:Genus], Name.ranks[rank]].max
    lines = classification_lines.
            select { |line_rank, _| Name.ranks[line_rank] > floor }
    return nil if lines.empty?

    str = lines.map { |line_rank, name| "#{line_rank}: _#{name}_" }.
          unshift("Domain: _Eukarya_").join("\r\n")
    Name.validate_classification(rank, str)
  end

  def classification_lines
    mycobank_record&.classification_lines.presence ||
      @record.classification_lines
  end

  def resolve_synonyms
    NameCompletion::SynonymResolver.new(
      name: @name, record: @record, mycobank: mycobank_record,
      client: @client
    ).resolve
  end

  def mycobank_record
    return @mycobank_record if defined?(@mycobank_record)

    @mycobank_record = find_mycobank_record
  end

  def find_mycobank_record
    return nil unless @mycobank.configured?

    @mycobank.name_search(@record.text_name).
      # MB number = IF record number (= registration #)
      find { |rec| rec.mycobank_nr == @record.record_number }
  rescue Mycobank::Error => e
    Rails.logger.warn("MycoBank lookup failed: #{e.message}")
    nil
  end
end
