# frozen_string_literal: true

class Inat
  # Builds and sends one digest email per notified user for what a
  # finished iNat import run brought in, in place of the per-naming
  # notifications that were suppressed while it ran (see
  # Naming.suppress_notifications). Reuses Naming#notified_user_reasons,
  # so a digest reaches the users the per-naming emails would have, minus
  # whoever started the import, and says why each one is hearing from it.
  # See #4757.
  class ImportDigest
    def self.deliver_for(inat_import)
      new(inat_import).deliver
    end

    # Caps a single digest's namings so the mailer's ActiveJob arguments
    # (a GlobalID per Naming, serialized into solid_queue_jobs.arguments)
    # stay well under MySQL's 65,535-byte TEXT column limit -- an import
    # with enough interested-user namings overflowed it, raising
    # Trilogy::ProtocolError 1406 and silently dropping every digest
    # after the offending one in iteration order (issue #5129).
    MAX_DIGEST_OBSERVATIONS = 500

    def initialize(inat_import)
      @inat_import = inat_import
    end

    def deliver
      recipients.each { |user, digest| deliver_one(user, digest) }
    end

    private

    # Isolated per user so one failure (oversized args or otherwise)
    # can't abort the rest of the loop the way an unrescued exception
    # inside `each` would.
    def deliver_one(user, digest)
      by_observation = digest[:namings].group_by(&:observation_id)
      total = by_observation.size
      capped = capped_namings(by_observation)
      log_truncation(user, total) if total > MAX_DIGEST_OBSERVATIONS

      InatImportDigestMailer.build(
        receiver: user, namings: capped, total_observations: total,
        reason: digest[:reason]
      ).deliver_later
    rescue StandardError => e
      Rails.logger.error(
        "InatImportDigestMailer enqueue failed for user #{user.id} " \
        "(inat_import #{@inat_import.id}): #{e.class}: #{e.message}"
      )
    end

    # Keeps whole observations intact -- never splits one observation's
    # namings across the cap -- trimming from the end once the cap is hit.
    def capped_namings(by_observation)
      if by_observation.size <= MAX_DIGEST_OBSERVATIONS
        return by_observation.values.flatten
      end

      by_observation.first(MAX_DIGEST_OBSERVATIONS).flat_map { |_id, ns| ns }
    end

    def log_truncation(user, total)
      Rails.logger.warn(
        "InatImportDigestMailer: truncating digest for user #{user.id} " \
        "from #{total} to #{MAX_DIGEST_OBSERVATIONS} observations " \
        "(inat_import #{@inat_import.id})"
      )
    end

    # { User => { namings:, reason: } }, keyed by the users each naming
    # would have notified, minus anyone who opted out of email.
    def recipients
      by_uid = notified_by_uid
      users = User.where(id: by_uid.keys).index_by(&:id)
      by_uid.filter_map do |uid, digest|
        user = users[uid]
        [user, digest] if user && !user.no_emails
      end.to_h
    end

    # Whoever started the import is left out: a naming the import itself
    # wrote is not news to the person who asked for the import, and for a
    # project's automatic import that person is the importer account.
    def notified_by_uid
      import_namings.each_with_object({}) do |naming, by_uid|
        naming.notified_user_reasons.each do |uid, reason|
          next if uid == @inat_import.user_id

          digest = (by_uid[uid] ||= { namings: [], reason: :owner })
          digest[:namings] << naming
          digest[:reason] = :interest if reason == :interest
        end
      end
    end

    # The namings this run created, not every naming the import record
    # holds. `Inat::ImportPass` reuses one record per project for every
    # automatic pass, so without the window each pass re-mails the
    # project's whole import history. `started_at` is set by the first job
    # of a run and inherited by its continuations, so the window covers a
    # multi-batch import once.
    def import_namings
      return Naming.none unless (since = @inat_import.started_at)

      Naming.joins(:observation).
        where(observations: { inat_import_id: @inat_import.id }).
        where(namings: { created_at: since.. }).
        includes(:observation, :name)
    end
  end
end
