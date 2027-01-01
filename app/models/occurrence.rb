# frozen_string_literal: true

#
#  = Occurrence Model
#
#  An Occurrence groups Observations of the same physical mushroom specimen.
#  Typically created when multiple people independently observe the same
#  specimen at large mushroom events.
#
#  == Attributes
#
#  id::                       unique numerical id
#  user_id::                  creator of the Occurrence
#  primary_observation_id::   FK to the default Observation
#  has_specimen::             cached: true if any observation has specimen
#  created_at::               timestamp
#  updated_at::               timestamp
#
class Occurrence < AbstractModel
  include Occurrence::ProjectGaps
  include Occurrence::Logging
  include Occurrence::SpecimenCache

  MAX_OBSERVATIONS = 10

  belongs_to :user
  belongs_to :primary_observation, class_name: "Observation"
  belongs_to :field_slip, optional: true
  has_many :observations, dependent: :nullify

  validates :field_slip_id, uniqueness: true, allow_nil: true

  # A slip written onto an existing Occurrence leaves its Observations'
  # occurrence_id unchanged, so their own citation callback does not run.
  after_commit :link_inat_citations, on: :update,
                                     if: :saved_change_to_field_slip_id?

  scope :observations, lambda { |obs|
    obs_ids = obs.is_a?(Array) ? obs.map(&:to_i) : [obs.to_i]
    joins(:observations).where(observations: { id: obs_ids }).distinct
  }
  scope :field_slips, lambda { |slips|
    slip_ids = slips.is_a?(Array) ? slips.map(&:to_i) : [slips.to_i]
    where(field_slip_id: slip_ids)
  }

  # Any logged-in user can edit an occurrence.
  def can_edit?(_user)
    true
  end

  validates :primary_observation, presence: true
  validate :primary_observation_must_belong_to_occurrence, on: :update
  validate :observation_count_within_limits, on: :update

  # Recalculate shared consensus across all observations. Every change
  # to an Occurrence's membership needs this: the Observations share
  # their Namings, so each must show the consensus of all of them.
  def recalculate_consensus!(user = nil, email: true)
    # Callers often loaded the members before changing them, and the
    # calculation reaches this association through the inverse. A query
    # rather than a lazy load works when the Occurrence came from a
    # strict-loading Observation.
    association(:observations).target = observations.scope.to_a
    obs = observations.naming_includes.first
    return unless obs

    Observation::NamingConsensus.new(obs).calc_consensus(user, email:)
  end

  # Per-key merge of the member observations' notes, for display on the
  # primary observation's show page (Observation#display_notes). The
  # primary's own value wins for any key it holds; a *blank* value on
  # the primary suppresses that key entirely (an explicit deletion of an
  # otherwise-inherited value); for a key the primary doesn't hold, the
  # most-recently-updated sibling with a non-blank value supplies it.
  #
  # Display-time only: the members' stored notes are never modified, so
  # each observation keeps its own notes intact on its own show page.
  # Returns a NotesHash, same as Observation#notes.
  def merged_notes
    primary, siblings = primary_and_ranked_siblings
    return NotesHash.new unless primary

    NotesHash.new(
      merged_notes_keys(primary, siblings).each_with_object({}) do |key, out|
        merge_notes_key(out, key, primary, siblings)
      end
    )
  end

  # For the primary's EDIT form: per notes key, the sibling values worth
  # offering as "adopt" choices -- DISTINCT (whitespace-trimmed) non-blank
  # sibling values that DIFFER from the primary's own value, winner-first
  # (most-recent sibling), each as [source_observation_id, value]. Only
  # keys with at least one such option are included. This covers both keys
  # the primary doesn't own (every sibling value differs from nothing) and
  # keys it owns where a sibling disagrees. The id lets the dropdown label
  # a long value by its source obs; the value is copied on adopt. Ordered
  # hash; keys in primary-then-most-recent-sibling order.
  def adopt_options_by_key
    primary, siblings = primary_and_ranked_siblings
    return {} unless primary

    all_notes_keys(primary, siblings).each_with_object({}) do |key, out|
      options = differing_sibling_options(key, primary, siblings)
      out[key] = options if options.any?
    end
  end

  # Notes keys any non-primary member holds a NON-BLANK value for. A
  # blank value the primary submits for one of these is a deliberate
  # suppression of the otherwise-inherited value (see merged_notes), so
  # the edit path must preserve it rather than compact it away. Keys
  # whose sibling values are all blank inherit nothing, so a blank there
  # is just an empty field and should be compacted as usual.
  def sibling_note_keys
    _primary, siblings = primary_and_ranked_siblings
    siblings.flat_map do |sib|
      sib.notes.keys.select { |key| sib.notes[key].to_s.strip.present? }
    end.uniq
  end

  # For the primary's EDIT form: per shared notes key, the value that
  # would be inherited if the primary held none of its own -- the
  # most-recent sibling's non-blank value (the same one merge_notes_key
  # picks). Lets the form's "Inherit" state show what it resolves to.
  def inherited_values_by_key
    _primary, siblings = primary_and_ranked_siblings
    sibling_note_keys.index_with do |key|
      siblings.find { |sib| sib.notes[key].to_s.strip.present? }&.
        notes&.[](key)
    end
  end

  # Auto-destroy if reduced to fewer than 2 observations,
  # unless linked to a field slip (which needs the occurrence).
  def destroy_if_incomplete!
    return unless observations.count < 2
    return if field_slip_id.present?

    reset_cross_observation_thumbnails
    destroy!
  end

  # Dissolve the occurrence: detach all non-primary observations.
  # If a field slip is linked, keep the occurrence with just the
  # primary. Otherwise destroy it entirely.
  def dissolve!(user = nil)
    non_primary = observations.where.not(id: primary_observation_id).to_a
    reset_cross_observation_thumbnails
    dissolve_transaction(non_primary)
    dissolve_log_and_recalculate(non_primary, user)
  end

  # Reset any thumbnail that points to an image belonging to a
  # different observation.  Called before destroying or dissolving.
  def reset_cross_observation_thumbnails
    observations.includes(:images).find_each do |obs|
      next if obs.thumb_image_id.nil?
      next if obs.image_ids.include?(obs.thumb_image_id)

      new_thumb = obs.images.order(:id).first
      obs.update!(thumb_image: new_thumb)
    end
  end

  # When an observation is removed from an occurrence, any sibling
  # whose thumbnail came from the departing observation needs a new one.
  def reassign_thumbnails_from(departing_obs)
    departing_image_ids = departing_obs.image_ids
    return if departing_image_ids.empty?

    observations.where.not(id: departing_obs.id).
      where(thumb_image_id: departing_image_ids).find_each do |obs|
        new_thumb = obs.images.order(:id).first
        obs.update!(thumb_image: new_thumb)
      end
  end

  # Create an occurrence manually from a set of observations.
  # The caller picks the default; selected_obs must include it.
  def self.create_manual(primary_obs, selected_obs, user)
    check_field_slip_conflicts!(selected_obs)
    check_max_observations!(selected_obs)

    occurrences = selected_obs.filter_map(&:occurrence).uniq
    occ = if occurrences.any?
            merge_into_manual(occurrences, primary_obs, selected_obs, user)
          else
            build_new(primary_obs, selected_obs, user)
          end
    occ.recalculate_consensus!(user)
    occ
  end

  # Reject if observations belong to more than one existing occurrence.
  def self.check_multiple_occurrences!(occurrences)
    return if occurrences.size <= 1

    occ = new
    occ.errors.add(:base, :occurrence_multiple_existing,
                   ids: occurrences.map(&:id).join(", "))
    raise(ActiveRecord::RecordInvalid.new(occ))
  end

  # Merge +absorbed+ occurrence into +keeper+. All observations from
  # +absorbed+ move to +keeper+, then +absorbed+ is destroyed.
  def self.merge!(keeper, absorbed, user = nil)
    merged_obs = absorbed.observations.to_a
    transaction do
      merged_obs.each do |obs|
        obs.update!(occurrence: keeper)
      end
      # Observation#cleanup_abandoned_occurrence normally destroys the
      # emptied occurrence as its last member moves; finish the job if
      # it survived (e.g. its primary was already dangling, so the
      # member-departure reassign path did not run).
      Occurrence.find_by(id: absorbed.id)&.destroy!
      keeper.recompute_has_specimen!
    end
    log_observation_added(merged_obs, user)
    keeper.recalculate_consensus!(user)
    keeper
  end

  # Check that no two observations belong to different field slips.
  def self.check_field_slip_conflicts!(obs_list)
    codes = obs_list.filter_map { |o| o.field_slip&.code }.uniq
    return if codes.size <= 1

    occ = new
    occ.errors.add(
      :base, :occurrence_field_slip_conflict,
      codes: ERB::Util.html_escape(codes.join(", "))
    )
    raise(ActiveRecord::RecordInvalid.new(occ))
  end

  # Raise if total observation count would exceed MAX_OBSERVATIONS.
  def self.check_max_observations!(obs_list)
    return if obs_list.size <= MAX_OBSERVATIONS

    occ = new
    occ.errors.add(:base, :occurrence_max_observations_exceeded,
                   max: MAX_OBSERVATIONS)
    raise(ActiveRecord::RecordInvalid.new(occ))
  end

  # Merge existing occurrences and add remaining observations.
  def self.merge_into_manual(occurrences, primary_obs, all_obs, user)
    keeper = occurrences.shift
    occurrences.each { |occ| merge!(keeper, occ, user) }
    newly_added = []
    all_obs.each do |obs|
      next if obs.occurrence_id == keeper.id

      obs.update!(occurrence: keeper)
      newly_added << obs
    end
    log_observation_added(newly_added, user) if newly_added.any?
    keeper.update!(primary_observation: primary_obs)
    keeper.recompute_has_specimen!
    keeper
  end
  private_class_method :merge_into_manual

  # Build and persist a brand-new occurrence with the given
  # observations.
  def self.build_new(primary_obs, all_obs, user)
    transaction do
      occ = create!(user: user, primary_observation: primary_obs)
      all_obs.each { |obs| obs.update!(occurrence: occ) }
      occ.recompute_has_specimen!
      log_observation_added(all_obs, user)
      occ
    end
  end
  private_class_method :build_new

  private

  def link_inat_citations
    return unless field_slip_id

    observations.where(reflected_at: nil).find_each do |obs|
      next unless Inat::CitationLinker.cites?(obs.notes)

      LinkInatCitationsJob.perform_later(obs.id)
    end
  end

  def primary_observation_must_belong_to_occurrence
    return if primary_observation_id.blank?
    return if primary_observation_belongs?

    errors.add(:primary_observation,
               :occurrence_primary_observation_must_belong)
  end

  def primary_observation_belongs?
    if observations.loaded?
      observations.any? { |o| o.id == primary_observation_id }
    else
      observations.where(id: primary_observation_id).exists?
    end
  end

  def observation_count_within_limits
    return if observations.count <= MAX_OBSERVATIONS

    errors.add(:observations, :occurrence_observations_max,
               max: MAX_OBSERVATIONS)
  end

  def dissolve_transaction(non_primary)
    transaction do
      non_primary.each { |obs| obs.update!(occurrence: nil) }
      if field_slip_id.present?
        reload
      else
        primary_observation.update!(occurrence: nil)
        reload.destroy!
      end
    end
  end

  def dissolve_log_and_recalculate(non_primary, user = nil)
    detached = non_primary
    detached += [primary_observation] if field_slip_id.blank?
    detached.each do |obs|
      Occurrence.log_observation_removed(obs, nil, user)
      Observation::NamingConsensus.new(obs).calc_consensus(user)
    end
  end

  # The primary observation and the siblings ordered most-recent-first,
  # resolved from the (eager-loaded) members rather than the
  # primary_observation association, which the show page's strict-loading
  # scope does not preload. Returns [nil, []] if the primary isn't among
  # the members (shouldn't happen given the belongs-to validation).
  def primary_and_ranked_siblings
    members = observations.to_a
    primary = members.find { |obs| obs.id == primary_observation_id }
    return [nil, []] unless primary

    siblings = members.
               reject { |obs| obs.id == primary_observation_id }.
               sort_by { |obs| [obs.updated_at, obs.id] }.reverse
    [primary, siblings]
  end

  # Every notes key on any member, primary's first then sibling-only.
  def all_notes_keys(primary, siblings)
    (primary.notes.keys + siblings.flat_map { |sib| sib.notes.keys }).uniq
  end

  # Distinct trimmed non-blank sibling values for `key` that differ from
  # the primary's own value, winner-first, as [observation_id, value].
  # Adopting copies a sibling's value verbatim, so return the RAW value;
  # trim only for the blank/agreement checks and de-duping, so the exact
  # stored text (incl. leading/trailing whitespace) survives an adopt.
  def differing_sibling_options(key, primary, siblings)
    own = primary.notes[key].to_s.strip
    seen = Set.new
    siblings.filter_map do |sib|
      raw = sib.notes[key].to_s
      normalized = raw.strip
      next if normalized.blank? || normalized == own || !seen.add?(normalized)

      [sib.id, raw]
    end
  end

  # Primary's keys first, in its own order, then any keys only siblings
  # carry (most-recent sibling first). Keys are already space-normalized
  # symbols (Observation.notes_normalized_key), so direct comparison
  # matches the same way the rest of the app treats notes keys.
  def merged_notes_keys(primary, siblings)
    keys = primary.notes.keys.dup
    siblings.each do |sib|
      sib.notes.each_key { |key| keys << key unless keys.include?(key) }
    end
    keys
  end

  def merge_notes_key(out, key, primary, siblings)
    if primary.notes.key?(key)
      # Primary holds the key: its value wins, but a blank suppresses.
      out[key] = primary.notes[key] if primary.notes[key].present?
    elsif (sib = siblings.find { |obs| obs.notes[key].present? })
      out[key] = sib.notes[key]
    end
  end
end
