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

    # Left for a person, on the Project's Slip Review page.
    REVIEW = [:other_slip, :implausible, :occurrence_full].freeze

    # A number after "iNat" may be written in groups ("INat 387345 385"),
    # as the slip read accepts it, so single spaces and dashes join it.
    CITED_REF = %r{observations/(\d{6,})|iNat[^0-9]{0,4}(\d(?:[ \-–]?\d){5,})}i

    def self.cited_ids(notes)
      notes.to_s.scan(CITED_REF).flatten.compact.
        map { |id| id.delete("^0-9") }.uniq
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
      record_for_review(outcome) if REVIEW.include?(outcome.status)
      return outcome unless outcome.status == :linkable

      reflection = Observation.find(outcome.reflection_id)
      NativeLink.link!(native: @native, reflection: reflection, user: @user)
      add_to_project(reflection)
      outcome.with(status: :linked)
    end

    def record_for_review(outcome)
      FieldSlipReviewItem.record!(
        project: slip.project, observation: @native, kind: "citation",
        code: outcome.inat_id, reason: outcome.status
      )
    end

    # The slip's Project holds every Observation of its Occurrence. A copy
    # breaking the Project's constraints joins too, and shows on its
    # Constraint Violations page.
    def add_to_project(reflection)
      project = slip.project
      return unless project
      return if project.observations.exists?(id: reflection.id)

      project.add_observation(reflection)
    end
  end
end
