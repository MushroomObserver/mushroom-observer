# frozen_string_literal: true

# Fills a new or edited Name's blank ICN identifier, author, citation and
# classification. See NameCompletion::Completer.
# When more than one IF record could be the Name, the webmaster gets an
# email listing them, and the Name is left as it was.
class NameCompletionJob < ApplicationJob
  queue_as :maintenance

  # One request at a time across every queued Name: an iNat import can
  # create dozens at once, and IF is a free service.
  limits_concurrency(to: 1, key: "index_fungorum", duration: 5.minutes)

  retry_on IndexFungorum::Error, wait: :polynomially_longer,
                                 attempts: 3 do |job, error|
    job.log("gave up: #{error.message}")
  end

  def self.complete_later(name, resolve_synonyms: true)
    return unless MO.complete_names
    return unless NameCompletion::Completer.applicable?(name)

    perform_later(name.id, resolve_synonyms:)
  end

  # Takes an id: the Name may be merged away before this runs.
  def perform(name_id, resolve_synonyms: true)
    return unless (name = Name.find_by(id: name_id))

    result = NameCompletion::Completer.new(name, resolve_synonyms:).complete
    log("#{name.search_name}: #{result.outcome} #{result.note}".strip)
    email_webmaster(name, result) if result.outcome == :ambiguous
  end

  private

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
