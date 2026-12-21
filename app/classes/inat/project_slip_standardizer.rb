# frozen_string_literal: true

class Inat
  # Standardizes one imported observation's project and field-slip
  # associations against the import's target project (#5259). No-op
  # when the import has no project.
  #
  # Two entry points:
  #
  # `standardize(observation, inat_id:)` runs inline, right after the
  # importer creates the observation. Priority order:
  #
  #   1. iNat-linked native partner: a native (non-reflection)
  #      observation whose notes cite this observation's iNat number
  #      and which carries a field slip is the same physical specimen
  #      scanned at the foray. The import observation joins that
  #      native's occurrence (its correct slip wins); the native stays
  #      primary, since a reflection may not be an occurrence's
  #      primary. A slip already on the import observation yields via
  #      `Occurrence.merge!`. Failing a citation, a native whose
  #      MycoMap voucher number matches the iNat "Voucher Number(s)"
  #      field is the same partner.
  #   2. A slip already attached (reused/spare, wrong project): the
  #      slip is reassigned to the target project.
  #   3. A target-prefix code in the notes (the collector wrote the
  #      code in the iNat description): attach it.
  #   4. Otherwise, just add the observation to the project.
  #
  # `reconcile_after_attach(observation)` is the case-2 hook for slips
  # the asynchronous QR scan attaches later (the scan is an
  # `ObservationImage` callback, not part of the import pipeline, so
  # it settles after the inline pass ran).
  #
  # Membership respects the plan's constraint rule: an import run by a
  # project admin adds every observation; anyone else's adds respect
  # the project's constraints, and the observations kept out are
  # recorded on the import for review.
  class ProjectSlipStandardizer
    INAT_REF = %r{(?:observations/|iNat[^0-9]{0,4})(\d{6,})}i
    MYCOMAP_VOUCHER_KEY = :MycoMap_Voucher_Number

    # Values of the iNat "Voucher Number(s)" observation field, upcased.
    # One field may list several numbers.
    def self.voucher_numbers(inat_obs_fields)
      inat_obs_fields&.find do |field|
        field[:field_id] == Inat::Constants::VOUCHER_NUMBERS_FIELD_ID
      end&.dig(:value).to_s.upcase.split(/[\s,;]+/).compact_blank
    end

    def self.reconcile_after_attach(observation)
      import = observation.inat_import
      return unless import&.project_id

      new(import).reconcile_slip(observation)
    end

    def initialize(inat_import)
      @import = inat_import
      @project = inat_import.project
      @prefix = @project&.field_slip_prefix.to_s
    end

    def active?
      @project.present?
    end

    # The row lock reloads the observation: a field slip scan of one of
    # its photos may have given it an occurrence since the importer
    # loaded it, and linking from the stale copy would strand that
    # occurrence.
    def standardize(observation, inat_id:, vouchers: [])
      return unless active?

      # `with_lock` refuses a record carrying unsaved changes, and the
      # importer hands this one over after a chain of writes rather than
      # fresh from the database. The lock reloads it anyway, so the
      # reload here is just the discard of those changes.
      observation.reload if observation.changed?
      observation.with_lock do
        link_observation(observation, inat_id.to_s, vouchers)
        ensure_member(observation)
      end
    end

    # Case 2 for a slip attached after the inline pass (QR scan,
    # review save): move a wrong-project slip to the target project
    # and keep a native member primary.
    def reconcile_slip(observation)
      return unless active?

      slip = observation.occurrence&.field_slip
      return unless slip

      reassign_slip(slip)
      keep_native_primary(observation.occurrence)
      ensure_member(observation)
    end

    private

    def link_observation(observation, inat_id, vouchers)
      native = native_partner(observation, inat_id) ||
               voucher_partner(observation, vouchers)
      if native
        link_to_native(observation, native)
      elsif (slip = observation.occurrence&.field_slip)
        reassign_slip(slip)
      elsif (code = notes_slip_code(observation))
        attach_from_notes(observation, code)
      end
    end

    # A native observation citing this iNat number in its notes and
    # carrying a field slip. Reflections are excluded -- another
    # import's copy of the same record is not a foray scan.
    def native_partner(observation, inat_id)
      return nil if inat_id.blank?

      Observation.where(Observation[:notes].matches("%#{inat_id}%")).
        where(reflected_at: nil).where.not(id: observation.id).
        includes(occurrence: :field_slip).
        find { |cand| native_match?(cand, inat_id) }
    end

    def native_match?(cand, inat_id)
      cand.occurrence&.field_slip_id &&
        cand.notes.to_s.scan(INAT_REF).flatten.include?(inat_id)
    end

    # A native observation on one of this project's slips whose
    # MycoMap voucher number equals one on the iNat observation. Only
    # links when the number names a single occurrence: the same number
    # typed onto two specimens' slips is left for review.
    def voucher_partner(observation, vouchers)
      vouchers.each do |voucher|
        natives = voucher_natives(observation, voucher)
        return natives.first if natives.map(&:occurrence_id).uniq.one?
      end
      nil
    end

    def voucher_natives(observation, voucher)
      Observation.where(Observation[:notes].matches("%#{voucher}%")).
        where(reflected_at: nil).where.not(id: observation.id).
        joins(occurrence: :field_slip).
        where(field_slips: { project_id: @project.id }).
        select { |cand| cand_voucher(cand) == voucher }
    end

    def cand_voucher(cand)
      cand.notes[MYCOMAP_VOUCHER_KEY].to_s.strip.upcase
    end

    # Case 1: join the native's occurrence; its slip wins.
    def link_to_native(observation, native)
      return if observation.occurrence_id == native.occurrence_id

      if observation.occurrence_id
        Occurrence.merge!(native.occurrence, observation.occurrence,
                          @import.user)
      else
        observation.update!(occurrence: native.occurrence)
        Occurrence.touch_primary(native.occurrence, exclude: [observation],
                                                    user: @import.user)
      end
      adopt_reflection_location(native, observation)
    end

    # The native was usually created in the id room with a rough
    # default location; the reflection just linked to it carries
    # iNaturalist's resolved location. Adopt it onto the native when
    # iNat did not obscure it and it differs (#5317 follow-up).
    # update_columns: a location correction on an existing observation
    # should not email its watchers or churn its RssLog during an
    # import. gps_dubious is copied -- the native adopts the
    # reflection's coords and location, so it inherits its status.
    def adopt_reflection_location(native, reflection)
      return if reflection.gps_hidden || reflection.lat.nil? ||
                reflection.lng.nil?
      return if same_location?(native, reflection)

      native.update_columns(adopted_location_attributes(reflection))
    end

    # update_columns bypasses check_hidden, which would force gps_hidden
    # true for a hidden location; honor it here so a hidden adopted
    # location can't leave gps_hidden false.
    def adopted_location_attributes(reflection)
      {
        lat: reflection.lat, lng: reflection.lng, alt: reflection.alt,
        location_id: reflection.location_id, where: reflection.where,
        gps_hidden: reflection.location&.hidden || false,
        gps_dubious: reflection.gps_dubious,
        updated_at: Time.zone.now
      }
    end

    def same_location?(native, reflection)
      native.location_id == reflection.location_id &&
        native.lat && reflection.lat &&
        (native.lat - reflection.lat).abs <= 0.0001 &&
        (native.lng.to_f - reflection.lng.to_f).abs <= 0.0001
    end

    # Case 2. Set the column directly: `FieldSlip#project=` gates on
    # the current user's add-slip permission and silently keeps nil
    # here. The change fires `cascade_project_change`, which files the
    # occurrence's observations into the project -- or, when one of
    # them violates the project's constraints, declines and leaves the
    # slip without a project. An admin's import keeps the slip and adds
    # the violating observations anyway (#4932 invariant 1), for the
    # Constraint Violations page.
    def reassign_slip(slip)
      return if slip.project_id == @project.id

      slip.update!(project_id: @project.id)
      return unless admin_import? && slip.reload.project_id.nil?

      slip.update_column(:project_id, @project.id)
      slip.occurrence&.observations&.each do |obs|
        @project.add_observation(obs, unreviewed: unreviewed?)
      end
    end

    # Case 3: attach the slip named by a target-prefix code found in
    # the notes.
    def attach_from_notes(observation, code)
      FieldSlip::Attacher.attach(observation: observation, code: code,
                                 user: observation.user, join_in_use: true)
      keep_native_primary(observation.reload.occurrence)
    end

    # A reflection may not be an occurrence's primary. When one is (an
    # occurrence the slip scan created around the import), hand primary
    # to the oldest native member; an all-reflection occurrence keeps
    # the reflection.
    def keep_native_primary(occurrence)
      return unless occurrence

      occurrence.reload
      return unless occurrence.primary_observation&.reflection?

      native = occurrence.observations.reject(&:reflection?).min_by(&:id)
      occurrence.update!(primary_observation: native) if native
    end

    # The first target-prefix code in the observation's notes.
    def notes_slip_code(observation)
      return nil if @prefix.blank?

      observation.notes.to_s[/\b#{Regexp.escape(@prefix)}-\d{1,6}\b/i]&.
        upcase
    end

    def ensure_member(observation)
      return if member?(observation)

      enroll_importer
      if admin_import? || !@project.violates_constraints?(observation)
        @project.add_observation(observation, unreviewed: unreviewed?)
      else
        @import.add_constraint_violation_obs(observation.id)
      end
    end

    # Filing observations into a project enrolls the importer, the way
    # the field-slip attach path's `apply_project` does (#4932
    # invariant 4: whoever puts observations in a project is a
    # member). The form gate already refused a project the user can
    # neither join nor administer.
    def enroll_importer
      return if @enrolled

      @enrolled = true
      return if @project.member?(@import.user)

      @project.join(@import.user)
    end

    def member?(observation)
      @project.observations.exists?(id: observation.id)
    end

    def admin_import?
      @project.is_admin?(@import.user)
    end

    # Nobody has looked at what the cycle brings in, which is what
    # the review queue is for (#5853).
    def unreviewed?
      @import.automatic?
    end
  end
end
