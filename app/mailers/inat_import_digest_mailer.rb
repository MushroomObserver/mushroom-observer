# frozen_string_literal: true

# One digest per interested user, summarizing the observations an iNat
# import added that match names they follow. Sent once at the end of an
# import instead of a NameProposalMailer/NamingTrackerMailer for every
# imported naming — the batching that keeps a large import from flooding
# the mail queue. See #4757.
class InatImportDigestMailer < ApplicationMailer
  after_action :news_delivery, only: [:build]

  def build(receiver:, namings:, total_observations: nil, reason: :interest)
    setup_user(receiver)
    total = total_observations || namings.map(&:observation_id).uniq.size
    subject = subject_for(reason, total)
    debug_log(:inat_import_digest, nil, receiver, count: total.to_s)
    mo_mail(subject, to: receiver,
                     view_params: { subject:, receiver:, namings:,
                                    total_observations: total, reason: })
  end

  private

  # A recipient reached as the observation's owner follows nothing, so
  # the interest wording would be false for them.
  def subject_for(reason, count)
    return :email_subject_inat_import_digest.l(count: count) unless
      reason == :owner

    :email_subject_inat_import_digest_owner.l(count: count)
  end
end
