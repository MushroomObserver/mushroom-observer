# frozen_string_literal: true

# Email-notification behavior for Naming: the per-naming notifications sent
# on save, the recipient computation the iNat import digest reuses, and the
# suppression switch bulk creators use to batch instead of flooding. See
# #4757.
#
# create_emails (per-naming send) and notified_user_ids (digest recipients)
# share the same recipient helpers — notification_trackers and
# interested_users — so the two paths can never drift apart.
module Naming::Notify
  extend ActiveSupport::Concern

  class_methods do
    # Bulk changers (the iNat importer, Name#merge) wrap naming saves in this
    # block so create_emails sends nothing per-naming; the caller then sends
    # one digest per interested user instead of thousands of individual
    # emails.
    # Thread-local so concurrent requests/jobs don't affect each other.
    def suppress_notifications
      previous = Thread.current[:naming_suppress_notifications]
      Thread.current[:naming_suppress_notifications] = true
      yield
    ensure
      Thread.current[:naming_suppress_notifications] = previous
    end

    def notifications_suppressed?
      Thread.current[:naming_suppress_notifications] || false
    end
  end

  # Send email notifications after creating or changing the Name.
  def create_emails
    return unless @name_changed

    @name_changed = false
    return if self.class.notifications_suppressed?

    @initial_name_id = name_id
    taxa = notification_taxa
    notify_trackers(taxa)
    notify_interested(taxa)
  end

  # Union of user ids create_emails would notify (name-trackers + interested
  # users, minus the user who acted: the namer, unless a name merge moved
  # the naming). Does not filter no_emails — the digest caller does that
  # once for the whole batch. Lets an import or a merge send one digest per
  # user instead of firing per-naming emails.
  def notified_user_ids(actor_id: user_id)
    Set.new(notified_user_reasons(actor_id: actor_id).keys)
  end

  # The same users, each mapped to why they are notified: :interest for a
  # name tracker, an observation interest or a name interest, :owner for
  # the observation's owner, reached through their naming-email
  # preference with no interest of theirs matching. A user who is both is
  # :interest, the stronger claim and the one the import digest's
  # interest wording describes.
  def notified_user_reasons(actor_id: user_id)
    reasons = owner_notified_ids.index_with(:owner)
    interest_notified_ids(notification_taxa).each do |uid|
      reasons[uid] = :interest
    end
    reasons.except(actor_id)
  end

  private

  # The name and its synonyms, then the approved name's ancestor taxa (and
  # Lichen, for lichens) — the chain subscribers are matched along. Most
  # specific first, so a user's closest tracker is the one they hear from.
  def notification_taxa
    taxa = name.synonyms + name.approved_name.all_parents
    taxa.push(Name.find_by(text_name: "Lichen")) if name.is_lichen?
    taxa.uniq
  end

  # NameTrackers to notify along the taxon chain: not the namer, specimen
  # requirement satisfied, deduped to the first tracker seen per user.
  def notification_trackers(taxa)
    seen = Set.new
    taxa.flat_map do |taxon|
      NameTracker.where(name: taxon).includes(:user).select do |tracker|
        tracker.user_id != user_id &&
          (!tracker.require_specimen || observation&.specimen) &&
          seen.add?(tracker.user_id)
      end
    end
  end

  def notify_trackers(taxa)
    notification_trackers(taxa).each do |tracker|
      next if tracker.user.no_emails

      NamingTrackerMailer.build(
        receiver: tracker.user, naming: self, name_tracker: tracker
      ).deliver_later
      notify_tracker_observer(tracker)
    end
  end

  # Conditionally notify the observer when the tracker carries a note
  # template (and isn't the observer themselves — no self-email).
  def notify_tracker_observer(tracker)
    return unless tracker.note_template.present? && tracker.approved &&
                  tracker.user != observation.user

    NamingObserverMailer.build(
      receiver: observation.user, naming: self, name_tracker: tracker
    ).deliver_later
  end

  # Users interested in the observation or the name chain: the owner (when
  # they want naming email), positive observation interests, and positive
  # name interests. Negative observation interest removes the owner;
  # negative name interest does not (name disinterest shouldn't override
  # obs interest).
  def interested_users(taxa)
    return [] unless observation

    User.where(id: owner_notified_ids + watching_interest_ids(taxa)).to_a
  end

  # The observation's owner, when their naming-email preference is on and
  # they have not set the observation to ignore.
  def owner_notified_ids
    obs = observation
    owner = obs&.user
    return [] unless owner&.email_observations_naming
    return [] if owner_ignores?(obs, owner)

    [owner.id]
  end

  def owner_ignores?(obs, owner)
    obs.interests.any? { |i| i.user_id == owner.id && !i.watching? }
  end

  # Everyone a naming reaches through something they asked for: a tracker
  # along the taxon chain, a watched observation, or a watched name.
  def interest_notified_ids(taxa)
    ids = Set.new(notification_trackers(taxa).map(&:user_id))
    ids.merge(watching_interest_ids(taxa))
    ids
  end

  def watching_interest_ids(taxa)
    interests = observation ? observation.interests.to_a : []
    taxa.each { |taxon| interests.concat(taxon.interests.to_a) }
    interests.select(&:watching?).map(&:user_id)
  end

  def notify_interested(taxa)
    recipients = interested_users(taxa).reject(&:no_emails) - [user]
    recipients.each do |receiver|
      NameProposalMailer.build(
        sender: user, receiver: receiver, naming: self, observation: observation
      ).deliver_later
    end
  end
end
