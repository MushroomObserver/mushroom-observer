# frozen_string_literal: true

class Inat
  # Joins the import copies of the iNat records a foray Observation's
  # notes cite to that Observation's Occurrence, the way the import's
  # standardization does for a copy arriving after the citation
  # (`ProjectSlipStandardizer` case 1). This covers the other order:
  # the number written in after the copy came in.
  #
  # Acts only for a native Observation whose Occurrence holds a field
  # slip, which is what makes it the foray record of the specimen.
  # `plan` says what `link!` would do, writing nothing.
  class CitationLinker
    # A 2026 iNat id has nine digits and one from 2021 on has eight; a
    # shorter or longer cited number is a typo more often than a record
    # that old, so it is reported rather than looked up.
    PLAUSIBLE_LENGTH = (8..9)

    Outcome = Data.define(:inat_id, :status, :reflection_id)

    def self.cited_ids(notes)
      notes.to_s.scan(ProjectSlipStandardizer::INAT_REF).flatten.uniq
    end

    def self.cites?(notes) = cited_ids(notes).any?

    def initialize(native, user: native.user)
      @native = native
      @user = user
    end

    def applicable?
      !@native.reflection? && slip.present?
    end

    def plan
      return [] unless applicable?

      self.class.cited_ids(@native.notes).map { |id| outcome_for(id) }
    end

    def link!
      return [] unless applicable?

      @native.with_lock do
        plan.map { |outcome| perform(outcome) }
      end
    end

    private

    def slip
      @native.occurrence&.field_slip
    end

    def outcome_for(inat_id)
      reflection = import_copy(inat_id)
      status = if !PLAUSIBLE_LENGTH.cover?(inat_id.size) then :implausible
               elsif reflection.nil? then :no_import_copy
               else status_with(reflection)
               end
      Outcome.new(inat_id: inat_id, status: status,
                  reflection_id: reflection&.id)
    end

    def status_with(reflection)
      occurrence = reflection.occurrence
      return :already_linked if occurrence&.id == @native.occurrence_id
      return :other_slip if occurrence&.field_slip_id
      return :occurrence_full if overflows?(reflection)

      :linkable
    end

    def overflows?(reflection)
      ids = @native.occurrence.observation_ids | [reflection.id] |
            (reflection.occurrence&.observation_ids || [])
      ids.size > Occurrence::MAX_OBSERVATIONS
    end

    def import_copy(inat_id)
      link = ExternalLink.import.find_by(
        target_type: "Observation", external_site: ExternalSite.inaturalist,
        external_id: inat_id
      )
      Observation.find_by(id: link&.target_id)
    end

    def perform(outcome)
      return outcome unless outcome.status == :linkable

      reflection = Observation.find(outcome.reflection_id)
      NativeLink.link!(native: @native, reflection: reflection, user: @user)
      add_to_project(reflection)
      outcome.with(status: :linked)
    end

    # The slip's Project holds every Observation of its Occurrence, short
    # of one breaking the Project's constraints, which is left for its
    # Constraint Violations page to raise.
    def add_to_project(reflection)
      project = slip.project
      return unless project
      return if project.observations.exists?(id: reflection.id)
      return if project.violates_constraints?(reflection)

      project.add_observation(reflection)
    end
  end
end
