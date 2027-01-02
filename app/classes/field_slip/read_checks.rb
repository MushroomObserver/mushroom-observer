# frozen_string_literal: true

class FieldSlip
  # Checks on a slip read's values that agreeing with the Observation
  # cannot settle, since the Observation's values may have been filled
  # from this same read:
  #
  # :inat_not_linked -- the iNat number read names no iNat Observation
  #   in the Observation's Occurrence. `suggestion` is an iNat copy on
  #   the slip's Project one digit away, a likely misread.
  # :inat_out_of_range -- the number also falls outside the iNat numbers
  #   the Project's copies span.
  # :not_a_code -- a code field holds no digit ("Entoloma" in Other
  #   Codes), so the read is probably text from another box.
  #
  # A read with any of these stays on the Slip Review list.
  class ReadChecks
    Problem = Data.define(:field, :kind, :suggestion, :number)

    CODE_NOTES = %w[DNA VCP Other_Codes MycoMap_Voucher_Number
                    Voucher_Number].freeze

    attr_reader :extract

    # copies: the slip's Project's iNat copies, for a caller checking
    # many reads of one Project (see ProjectInatCopies).
    # agreeing: the fields whose read the Observation already holds.
    def initialize(extract, copies: nil, agreeing: [])
      @extract = extract
      @template = extract.template
      @copies = copies
      @agreeing = agreeing
    end

    def problems
      @problems ||= [*inat_problems, *code_problems]
    end

    def for_field(field) = problems.select { |problem| problem.field == field }

    # The iNat number the read gives, from the iNat field or written in
    # another (see FormObject::FieldSlipReview.misplaced_inat_id).
    def inat_number
      return @inat_number if defined?(@inat_number)

      @inat_number = read_inat_number
    end

    def inat_linked? = linked?(inat_number)

    private

    def linked?(number)
      return false unless number && observation

      ExternalLink.where(external_site: inat_site, target_type: "Observation",
                         target_id: occurrence_ids,
                         external_id: number).exists?
    end

    def read_inat_number
      field = @template.inat_codes_field
      number = @template.inat_code_in(@extract.value_for(field))
      return number if number

      misplaced = FormObject::FieldSlipReview.misplaced_inat_id(@extract,
                                                                @template)
      misplaced && misplaced[:value].gsub(/\D/, "")
    end

    def inat_problems
      return [] if !inat_number || inat_linked? || held_number_confirmed?

      problems = [inat_problem(:inat_not_linked, copies&.near(inat_number))]
      if copies&.outside?(inat_number)
        problems << inat_problem(:inat_out_of_range, nil)
      end
      problems
    end

    def inat_problem(kind, suggestion)
      Problem.new(field: @template.inat_codes_field, kind:, suggestion:,
                  number: inat_number)
    end

    # A read that agrees with a number the Observation holds and the
    # Occurrence has a copy of leaves nothing to check ("B86 693065"
    # for 386693065).
    def held_number_confirmed?
      field = @template.inat_codes_field
      @agreeing.include?(field) && linked?(held_inat_number(field))
    end

    def held_inat_number(field)
      key = @template.fields[field].to_s.delete_prefix("notes.").to_sym
      @template.inat_code_in(observation.notes.to_h[key].to_s)
    end

    def code_problems
      @template.fields.filter_map do |field, target|
        next unless code_target?(target)

        value = @extract.value_for(field).to_s.strip
        next if value.empty? || value.match?(/\d/)

        Problem.new(field:, kind: :not_a_code, suggestion: nil, number: nil)
      end
    end

    def code_target?(target)
      key = target.to_s
      key.start_with?("notes.") &&
        CODE_NOTES.include?(key.delete_prefix("notes."))
    end

    def copies
      return @copies if @copies

      project = slip_project
      @copies = project && ProjectInatCopies.new(project)
    end

    def slip_project
      slip = observation&.occurrence&.field_slip
      slip&.event_project ||
        FieldSlipReviewItem.prefix_project(
          @extract.value_for(@template.code_field).to_s
        )
    end

    def observation
      return @observation if defined?(@observation)

      @observation = @extract.observation
    end

    def occurrence_ids
      observation.occurrence&.observation_ids.presence || [observation.id]
    end

    def inat_site = ExternalSite.inaturalist
  end
end
