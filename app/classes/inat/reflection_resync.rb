# frozen_string_literal: true

require "json"

class Inat
  # Applies one iNaturalist fetch result to one read-only reflection
  # (#4215): refreshes the source-owned scalar core (date / location /
  # GPS / notes), runs the sequence, taxon and image engines, handles a
  # source that was deleted on iNat, stamps
  # `last_synced_at`, and logs the outcome as the admin actor. This is
  # the per-reflection unit shared by both sync triggers -- the
  # occurrence-wide "Sync now" button (Inat::ObservationResyncer) and the
  # scheduled daily batch (Inat::ReflectionBatchResyncer) -- so the
  # fields touched and the logging stay identical no matter what started
  # the sync.
  #
  # Runs BELOW the read-only edit guard: that guard blocks the web/API
  # edit actions, while this writes the records directly, so it can
  # refresh reflections nobody is allowed to hand-edit.
  class ReflectionResync
    # Per-reflection outcome; status is one of :synced, :unchanged,
    # :source_deleted, :fetch_failed. `reasons` is diagnostic only
    # (diagnostic only; used by tests) -- which sub-check(s) made a :synced
    # result true, e.g. [:scalars, :taxon_sync], so a status that
    # looks wrong can be traced to the check that set it instead of
    # needing to be reproduced.
    Result = Data.define(:status, :observation, :reasons)

    # Messages from the sequence, taxon and image engines that declined
    # to act (ambiguous locus pairings, invalid iNat values, names MO
    # can't resolve, photos that failed to import or are used elsewhere);
    # the batch job sends them to #alerts alongside the back-link
    # mismatches.
    attr_reader :alerts

    # requested_by: the MO user who pressed "Sync now", or nil for the
    # scheduled batch. A placeholder (skeleton) reflection is upgraded to
    # a full reflection only when that user owns the iNat source.
    def initialize(requested_by: nil)
      @requested_by = requested_by
      @alerts = []
    end

    # The reflection's iNaturalist import link, or nil when it has none.
    def self.inat_link(reflection)
      link = reflection.import_link
      return nil unless link&.external_site&.name ==
                        ExternalSite::INATURALIST_NAME

      link
    end

    def self.inat_id(reflection)
      inat_link(reflection)&.external_id
    end

    # Turn one reflection plus the batch's (by_id, failed) into a Result.
    #   fetch failed (transient)  -> :fetch_failed, nothing touched;
    #   id present                -> :synced / :unchanged;
    #   id absent from results    -> depends on `absent:`.
    #
    # `absent:` is what a missing id means, which depends on how the
    # batch was fetched. A full fetch (the "Sync now" button) queried
    # every id, so a missing one is gone from iNat -> :deleted. An
    # incremental fetch (updated_since) returns only changed ids, so a
    # missing one merely didn't change -> :unchanged, untouched.
    def call(reflection, by_id, failed, absent: :deleted)
      return failed_result(reflection) if failed

      raw = by_id[self.class.inat_id(reflection).to_s]
      return absent_result(reflection, absent) unless raw

      inat_obs = Inat::Obs.new(JSON.generate(raw))
      name_before = reflection.name_id
      reconciled_before = reconciled_at(reflection)
      edit_state_before = edit_state(reflection)
      # Quiet: what the sync brings in happened on iNaturalist, which
      # reported it to a watching project there. The exceptions are
      # the name moving and the edits, raised below.
      result = ProjectAlert.suppress do
        apply(reflection, inat_obs)
      end
      report_name_move(reflection, inat_obs, name_before, reconciled_before)
      report_edits(reflection, edit_state_before, reconciled_before)
      result
    end

    private

    # What a project is told changed besides the name, read off the
    # reflection: the observation fields its snapshot lists, and the
    # location as iNaturalist shows it to anyone. A placeholder's
    # snapshot leaves the fields out, so it has none to compare.
    def edit_state(obs)
      edits = ProjectAlert::Edits
      fields = obs.placeholder? ? nil : edits.snapshot_fields(obs.notes)
      { fields: fields, place: edits.public_place(obs) }
    end

    # The poll sees none of this: an observation whose fields or
    # location changed carries no new identification. Like a name
    # move, nothing is said before MO knew the observation.
    def report_edits(obs, before, reconciled_before)
      return if reconciled_before.nil?

      after = edit_state(obs)
      edits = ProjectAlert::Edits.location(before[:place], after[:place])
      if before[:fields] && after[:fields]
        edits = ProjectAlert::Edits.fields(before[:fields], after[:fields]) +
                edits
      end
      ProjectAlert::Collector.touch_edits(obs, edits)
    end

    # A project told about an observation hears when the name moves
    # off the one it was told. That move takes the observation out
    # of the alert poll's taxon filter, so this is the only place it
    # shows -- and not from the Naming callbacks, which fire on
    # creation only: the sync often moves the name by re-voting a
    # naming it proposed earlier, which creates nothing.
    #
    # Nothing is said for a move MO cannot date to after it knew the
    # observation: catching up is not news.
    def report_name_move(obs, inat_obs, name_before, reconciled_before)
      return if reconciled_before.nil?
      return if obs.reload.name_id == name_before

      ProjectAlert::Collector.touch(obs, lead_naming(obs) || obs,
                                    provisional: provisional?(inat_obs))
    end

    # The naming the observation now reads from, so a later move to
    # another name is a row of its own rather than a repeat.
    def lead_naming(obs)
      obs.namings.find { |naming| naming.name_id == obs.name_id }
    end

    # iNaturalist marks a provisional taxon on the observation, and
    # also carries one as an observation field.
    def provisional?(inat_obs)
      inat_obs.provisional_taxon? || inat_obs.provisional_name.present?
    end

    # When MO last squared this reflection with iNaturalist. The import
    # is the first of those -- it built the records from a live fetch --
    # and `reflected_at` is what dates it, since the sync's own stamp
    # starts empty and the nightly batch reaches a reflection only when
    # iNaturalist reports it changed.
    def reconciled_at(reflection)
      self.class.inat_link(reflection)&.last_synced_at ||
        reflection.reflected_at
    end

    def absent_result(reflection, absent)
      return deleted(reflection) if absent == :deleted

      unchanged(reflection)
    end

    def failed_result(reflection)
      Result.new(status: :fetch_failed, observation: reflection, reasons: [])
    end

    # Not in this incremental batch's results, so unchanged on iNat: leave
    # the reflection alone, don't even stamp -- it wasn't fetched.
    def unchanged(reflection)
      Result.new(status: :unchanged, observation: reflection, reasons: [])
    end

    # Detect a change from what persists, not from the assigned values:
    # setting `location` triggers a callback that rewrites `where`, so an
    # in-memory `changed?` never converges. `saved_changes` (sans the
    # timestamp) reflects what actually moved.
    def apply(obs, inat_obs)
      upgrading = upgrade_placeholder?(obs, inat_obs)
      # Clear the flag before syncing, so the sync brings in full content.
      # Not in a transaction: the sync downloads photos, and a rollback
      # would not undo their uploads. If the sync raises, the next sync
      # brings in the full content; only the upgrade's log entry is lost.
      obs.update!(placeholder: false) if upgrading
      changed, reasons = sync_source_data(obs, inat_obs)
      reasons << :upgraded_from_placeholder if upgrading
      # Log after the sync's entries, so the upgrade is the newest one.
      log_upgrade(obs) if upgrading
      Result.new(status: changed || upgrading ? :synced : :unchanged,
                 observation: obs, reasons: reasons)
    end

    # Returns [whether anything changed, which sub-check(s) said so].
    def sync_source_data(obs, inat_obs)
      scalars_changed = sync_scalars(obs, inat_obs).present?
      outcomes = sync_engines(obs, inat_obs)
      omissions_changed = sync_skeleton_omissions(obs, inat_obs)
      mark_synced(obs)
      log_resync(obs) if scalars_changed || outcomes.any?(&:logs_resync?)
      reasons = sync_reasons(scalars_changed, omissions_changed, outcomes)
      [reasons.any?, reasons]
    end

    def sync_reasons(scalars_changed, omissions_changed, outcomes)
      reasons = []
      reasons << :scalars if scalars_changed
      reasons << :omissions if omissions_changed
      outcomes.each do |outcome|
        reasons << engine_name(outcome) if outcome.changed?
      end
      reasons
    end

    # :taxon_sync / :image_sync / :sequence_sync, from the Outcome's
    # own class (Inat::ReflectionResync::TaxonSync::Outcome, etc).
    def engine_name(outcome)
      outcome.class.name.split("::")[-2].underscore.to_sym
    end

    # A placeholder becomes a full reflection when the user requesting the
    # sync is the iNat observer, unless they have opted out of MO
    def upgrade_placeholder?(obs, inat_obs)
      obs.placeholder? && requested_by_inat_owner?(inat_obs) &&
        !Inat::OptOut.opted_out?(inat_obs[:user])
    end

    # The MO owner is unchanged.
    def log_upgrade(obs)
      obs.log(:log_observation_upgraded_from_placeholder, user: @requested_by)
    end

    def requested_by_inat_owner?(inat_obs)
      login = @requested_by&.inat_username.to_s
      login.present? && login.casecmp?(inat_obs[:user].to_h[:login].to_s)
    end

    # The saved changes, minus the timestamp. Empty without a save:
    # `saved_changes` would otherwise report the object's previous save,
    # such as the last sync's log entry moving `log_updated_at`.
    def sync_scalars(obs, inat_obs)
      obs.assign_attributes(scalar_attributes(obs, inat_obs))
      return {} unless obs.changed?

      obs.save!
      obs.saved_changes.except("updated_at")
    end

    # Taxon after sequences: it weighs its lead by sequence evidence, and
    # a name change usually accompanies new sequence data. Each outcome
    # says whether it changed anything and whether that change needs the
    # resync log entry (changes a model callback doesn't already log).
    def sync_engines(obs, inat_obs)
      engines(obs).map do |engine|
        collect_alerts(obs, engine.call(obs, inat_obs))
      end
    end

    def engines(obs)
      if obs.placeholder?
        # Placeholder omits sequences, which are iNat observation fields.
        [TaxonSync.new, ImageSync.new]
      else
        [SequenceSync.new, TaxonSync.new, ImageSync.new]
      end
    end

    def collect_alerts(obs, outcome)
      outcome.alerts.each do |message|
        @alerts << "Reflection obs #{obs.id} (iNat " \
                   "#{self.class.inat_id(obs)}): #{message}"
      end
      outcome
    end

    # The iNat obs is gone: keep every MO record intact, record the loss
    # on the activity log, and still stamp last_synced_at so the check ran.
    def deleted(obs)
      mark_synced(obs)
      obs.log(:log_observation_source_deleted, user: User.admin)
      Result.new(status: :source_deleted, observation: obs, reasons: [])
    end

    # update_column, not update!, so stamping the sync time isn't blocked
    # by validating unrelated fields on the link (e.g. a pre-existing
    # invalid URL) and doesn't bump its updated_at.
    def mark_synced(obs)
      self.class.inat_link(obs).update_column(:last_synced_at, Time.zone.now)
    end

    # Sync is owned by the admin account: anyone logged in may trigger
    # the button, and the scheduled batch has no triggering user at all,
    # so every resync is attributed to the system actor.
    def log_resync(obs)
      obs.log(:log_observation_resynced, user: User.admin)
    end

    # The source-owned scalar fields. `where` is excluded: a resolved
    # Location drives `where` via a callback, so assigning it too
    # would fight that callback. Date/notes/obscured always mirror
    # the source; specimen is MO-owned and left alone. Coordinates
    # sync only when iNat isn't obscuring the location -- the resync
    # fetches iNat unauthenticated, so an obscured observation's
    # public coordinate is blurred and would overwrite the
    # authenticated import's accurate one (#4215 degraded 1,421
    # reflections this way). The public point and accuracy always sync,
    # since the blurred values are what they hold.
    def scalar_attributes(obs, inat_obs)
      attrs = { when: inat_obs.when, notes: notes(obs, inat_obs),
                gps_hidden: inat_obs.obscured?,
                **inat_obs.public_gps_attributes }
      attrs.merge!(location_attributes(inat_obs)) unless inat_obs.obscured?
      attrs
    end

    # Kept current, so the placeholder's panel reflects the source; cleared
    # once the placeholder is upgraded. After the image engine, so a photo
    # it attached (MO already had an image of it) is not counted as not
    # imported. Returns whether it changed.
    def sync_skeleton_omissions(obs, inat_obs)
      omissions = skeleton_omissions(obs, inat_obs)
      changed = !omissions_equal?(obs.skeleton_omissions, omissions)
      obs.update!(skeleton_omissions: omissions) if changed
      changed
    end

    # Compares via JSON, not Ruby `==` -- `obs.skeleton_omissions` may
    # have just round-tripped through the serialized text column (a
    # reload earlier in the same sync, e.g. ImageSync#sync_thumbnail),
    # while `omissions` is a freshly-built Hash. JSON is what the
    # column stores either way, so it is the correct equality to test.
    def omissions_equal?(current, fresh)
      JSON.generate(current) == JSON.generate(fresh)
    end

    def skeleton_omissions(obs, inat_obs)
      return unless obs.placeholder?

      inat_obs.skeleton_omissions(
        imported_photo_ids: PhotoImporter.imported_photo_ids(
          obs, self.class.inat_link(obs).external_site
        ),
        opted_out: Inat::OptOut.opted_out?(inat_obs[:user])
      )
    end

    def notes(obs, inat_obs)
      if obs.placeholder?
        # A placeholder's notes are only the snapshot.
        inat_obs.skeleton_notes
      else
        inat_obs.notes
      end
    end

    # A present Location drives `where` from its own name via a callback,
    # so `where` is set only when no Location resolves (otherwise the two
    # flip back and forth without converging).
    def location_attributes(inat_obs)
      location = inat_obs.location
      attrs = { location: location, lat: inat_obs.lat, lng: inat_obs.lng }
      attrs[:where] = inat_obs.where if location.nil?
      attrs
    end
  end
end
