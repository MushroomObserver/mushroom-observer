# frozen_string_literal: true

# Fills a new or edited Name's blank ICN identifier, author, citation and
# classification. See NameCompletion::Completer.
# When more than one IF record could be the Name, the webmaster gets an
# email listing them, and the Name is left as it was.
# With announce, sends the webmaster the "created" email for a new Name
# afterwards, so it shows what was filled; it is sent even if the job fails.
class NameCompletionJob < ApplicationJob
  queue_as :maintenance

  # One request at a time across every queued Name: an iNat import can
  # create dozens at once, and IF is a free service.
  limits_concurrency(to: 1, key: "index_fungorum", duration: 5.minutes)

  retry_on IndexFungorum::Error, wait: :polynomially_longer,
                                 attempts: 3 do |job, error|
    job.log("gave up: #{error.message}")
    job.announce_after_failure
  end

  def self.applies_to?(name)
    MO.complete_names && NameCompletion::Completer.applicable?(name)
  end

  def self.complete_later(name, resolve_synonyms: true, announce: false)
    return unless applies_to?(name)

    perform_later(name.id, resolve_synonyms:, announce:)
  end

  # Takes an id: the Name may be merged away before this runs.
  def perform(name_id, resolve_synonyms: true, announce: false)
    return unless (name = Name.find_by(id: name_id))

    result = complete(name, resolve_synonyms)
    log("#{name.search_name}: #{result.outcome} #{result.note}".strip)
    name.reload.email_webmaster_created if announce
    email_webmaster(name, result) if result.outcome == :ambiguous
  end

  def announce_after_failure
    name_id, options = arguments
    return unless options&.dig(:announce)

    Name.find_by(id: name_id)&.email_webmaster_created
  end

  private

  def complete(name, resolve_synonyms)
    NameCompletion::Completer.new(name, resolve_synonyms:).complete
  rescue IndexFungorum::Error
    # retry_on announces once it gives up.
    raise
  rescue StandardError
    announce_after_failure
    raise
  end

  def email_webmaster(name, result)
    WebmasterMailer.build(
      sender_email: MO.noreply_email_address,
      subject: "Index Fungorum match unclear for #{name.search_name}",
      message: ambiguity_message(name, result)
    ).deliver_later
  end

  def ambiguity_message(name, result)
    [
      "#{MO.http_domain}/names/#{name.id}",
      "#{result.note}. Fill in the identifier, author and citation by hand.",
      "",
      *result.candidates.map { |record| candidate_line(record) }
    ].join("\n")
  end

  def candidate_line(record)
    "#{record.text_name} #{record.author} (#{record.status}) " \
      "https://www.indexfungorum.org/Names/NamesRecord.asp" \
      "?RecordID=#{record.record_number}"
  end
end
