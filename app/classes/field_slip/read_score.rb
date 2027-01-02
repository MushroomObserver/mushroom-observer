# frozen_string_literal: true

class FieldSlip
  # How risky it is to take a slip read without a person checking it.
  #
  # The read is applied to an unsaved copy of its Observation with the
  # same Applier the review page saves through, so a value the save
  # would rewrite into what the Observation already holds (an iNat
  # number into its link, initials into a User, an alias into a
  # Location) counts as the same value. What still differs is sorted
  # into kinds, and each difference earns points by how much its field
  # matters and how sure the read was. A read with no points matches
  # its Observation.
  #
  # The weights are a first guess, meant to be tuned against reads a
  # person has checked (script/score_slip_reads.rb ranks them).
  class ReadScore
    Difference = Data.define(:field, :kind, :read, :current, :points)

    # :format  -- the same value written another way.
    # :adds    -- the Observation holds nothing there yet, or only what
    #             the create form fills in by itself (the day it was
    #             entered, its owner as collector, a Location the read
    #             sits inside).
    # :near    -- a digit or two, a few days, a short distance apart:
    #             the signature of a misread, which would overwrite a
    #             good value with a wrong one.
    # :differs -- anything else.
    KIND_FACTORS = { format: 0, adds: 1, near: 3, differs: 2 }.freeze
    CONFIDENCE_FACTORS = { "high" => 1, "medium" => 1.5,
                           "low" => 2 }.freeze

    IDENTIFIER_NOTES = %w[DNA VCP iNaturalist Other_Codes
                          MycoMap_Voucher_Number Voucher_Number].freeze
    ID_BY_TARGET = :"notes.Field_Slip_ID_By"
    PERSON_TARGETS = [:collector, ID_BY_TARGET].freeze
    IDENTIFIER_WEIGHT = 10
    TARGET_WEIGHTS = { when: 8, collector: 5, place_name: 5, lat: 5,
                       lng: 5 }.freeze
    ID_NOTES_WEIGHT = 2
    NOTES_WEIGHT = 1
    NAME_WEIGHT = 4

    NEAR_DAYS = 3
    NEAR_EDITS = 2
    NEAR_DEGREES = 0.01
    # Coordinates are stored to four places.
    SAME_DEGREES = 0.0002
    NEAR_TEXT = 0.8
    LATIN_ENDING = /(?:rum|us|um|is|er|ra|a|e)\z/

    attr_reader :extract

    # copies: see ReadChecks.
    def initialize(extract, copies: nil)
      @extract = extract
      @template = extract.template
      @copies = copies
    end

    def score = differences.sum(&:points)
    def matches? = score.zero?

    # Nothing for a person to check: the read would change nothing on the
    # one Observation the photo belongs to, though it may write a value
    # another way, every value read could be used, and nothing in it
    # fails a ReadChecks check. A photo shared by several Observations
    # was scored against only the first of them.
    def settles_itself?
      sole_observation? && unusable_fields.empty? &&
        differences.all? { |diff| diff.kind == :format } &&
        checks.problems.empty?
    end

    def checks
      @checks ||= ReadChecks.new(@extract, copies: @copies,
                                           agreeing: agreeing_fields)
    end

    # The fields read whose value the Observation already holds.
    def agreeing_fields
      chosen.keys - differences.reject { |diff| diff.kind == :format }.
                    map(&:field)
    end

    # Marks the read reviewed, with no reviewer. The Observation keeps
    # its values as they are.
    def settle!
      return unless observation && settles_itself?

      @extract.mark_reviewed!(nil)
    end

    def differences
      @differences ||= [*field_differences, code_difference,
                        name_difference].compact
    end

    # Slip fields whose read the save could not use (a date or
    # coordinate that does not parse, half a coordinate pair): they
    # neither change the Observation nor agree with it.
    def unusable_fields
      differences
      skipped = @skipped_targets || []
      chosen.keys.select { |field| skipped.include?(@template.fields[field]) }
    end

    # The Name on the Observation that the ID read names: one of its
    # Namings, a synonym of one, a genus it falls in, or the same Name
    # with another Latin ending. Nil when the read names something else.
    def proposed_name
      read = name_read
      return nil if read.blank? || !observation

      bare = bare_name(read)
      proposed_names.find do |name|
        name_forms(name).any? do |form|
          form.start_with?(bare) || same_but_ending?(form, bare)
        end
      end&.text_name
    end

    private

    def sole_observation?
      ObservationImage.where(image_id: @extract.image_id).count == 1
    end

    def observation
      return @observation if defined?(@observation)

      @observation = Observation.find_by(id: @extract.observation&.id)
    end

    def field_differences
      return [] unless observation

      before = snapshot
      apply_read
      chosen.filter_map do |field, read|
        target = @template.fields[field]
        was = before[target]
        next if was == value_of(target)

        difference(field, read, was, kind_for(target, read, was))
      end
    end

    def apply_read
      @location_before = observation.location
      applier = Extractor::Applier.new(observation: observation,
                                       chosen: chosen, user: nil,
                                       template: @template,
                                       inat_code: inat_code?)
      applier.assign
      @skipped_targets = applier.skipped_targets
    end

    def chosen
      @chosen ||= @template.fields.filter_map do |field, target|
        value = @extract.value_for(field).to_s.strip
        [field, value] if target && loose(value).present?
      end.to_h
    end

    def inat_code?
      @template.inat_code?(@extract.value_for(@template.inat_codes_field))
    end

    def snapshot
      chosen.keys.to_h do |field|
        target = @template.fields[field]
        [target, value_of(target)]
      end
    end

    def value_of(target)
      key = target.to_s
      return column_value(target) unless key.start_with?("notes.")

      observation.notes.to_h[key.delete_prefix("notes.").to_sym].to_s
    end

    def column_value(target)
      case target
      when :place_name then observation.where.to_s
      when :lat, :lng then observation.send(target)&.to_f
      else observation.send(target).to_s
      end
    end

    def kind_for(target, read, was)
      return :adds if was.blank?

      now = value_of(target)
      case target
      when :when then date_kind(was, now)
      when :lat, :lng then coordinate_kind(was, now)
      when :place_name then location_kind(read, was)
      else text_kind(target, read, was, now)
      end
    end

    def date_kind(was, now)
      return :adds if was == observation.created_at&.to_date.to_s

      days = (Date.parse(was) - Date.parse(now)).abs
      days <= NEAR_DAYS ? :near : :differs
    end

    def coordinate_kind(was, now)
      apart = (was - now).abs
      return :format if apart < SAME_DEGREES

      apart <= NEAR_DEGREES ? :near : :differs
    end

    def location_kind(read, was)
      return :format if loose(was).start_with?(loose(read))
      return :adds if loose(read).end_with?(loose(was)) ||
                      inside_location_before?

      text_kind(:place_name, read, was, value_of(:place_name))
    end

    # The read names a place within the one the Observation holds --
    # the county or the foray's catch-all it was entered under.
    def inside_location_before?
      after = observation.location
      return false unless @location_before && after

      @location_before.contains?(*after.center)
    end

    def text_kind(target, read, was, now)
      return person_kind(read, was, now) if PERSON_TARGETS.include?(target)
      return identifier_kind(read, was) if identifier?(target)
      return :format if [read, now].any? { |text| loose(text) == loose(was) }

      loose(was).percent_match(loose(now)) >= NEAR_TEXT ? :near : :differs
    end

    def person_kind(read, was, now)
      return :format if same_person?(person(read), person(was))

      was = loose(person(was))
      names = [read, now].map { |text| loose(person(text)) }
      return :format if names.include?(was)
      return :adds if owner_names.include?(was)

      was.percent_match(names.last) >= NEAR_TEXT ? :near : :differs
    end

    # "D. Smullen" and "Dorothy C. Smullen" name the same person: the
    # same surname, and each given name either spelled out or as its
    # initial.
    def same_person?(read, was)
      read, was = [read, was].map { |text| name_words(text) }
      return false unless read.size > 1 && was.size > 1
      return false unless read.last == was.last

      givens_agree?(read[...-1], was[...-1])
    end

    def name_words(text) = text.downcase.scan(/[[:alpha:]]+/)

    def givens_agree?(read, was)
      fewer, more = [read, was].sort_by(&:size)
      fewer.zip(more).all? { |a, b| a.start_with?(b) || b.start_with?(a) }
    end

    # "George Hungerford (GeorgeHungerford)" names George Hungerford.
    def person(text) = text.to_s.sub(/\s*\(.*\)\s*\z/, "")

    def owner_names
      user = observation.user
      return [] unless user

      [user.name, user.login, user.unique_text_name].map { |n| loose(n) }
    end

    def identifier_kind(read, was)
      inat = @template.inat_code_in(read)
      stored = @template.inat_code_in(was)
      return :format if inat && inat == stored

      near_identifier(stored || loose(was), inat || loose(read))
    end

    # A prefix printed on the slip may be left off when it is written
    # ("9079" for "N26-9079"), so the shorter value is held against the
    # end of the longer -- but only when it is at least half as long,
    # or "16" would be a near miss of any number ending in 46.
    def near_identifier(was, read)
      short, long = [was, read].sort_by(&:length)
      return :differs if short.length * 2 < long.length
      return :format if long.end_with?(short)

      tail = long[-short.length..]
      tail.levenshtein_distance_to(short) <= NEAR_EDITS ? :near : :differs
    end

    def loose(text) = text.to_s.downcase.gsub(/[^[:alnum:]]+/, "")

    def identifier?(target)
      IDENTIFIER_NOTES.include?(target.to_s.delete_prefix("notes."))
    end

    def code_difference
      read, attached = @extract.code_mismatch
      return nil unless read

      kind = near_identifier(loose(attached), loose(read))
      difference(@template.code_field, read, attached, kind,
                 weight: IDENTIFIER_WEIGHT)
    end

    def name_difference
      read = name_read
      return nil if read.blank? || !observation

      bare = bare_name(read)
      return nil if known_names.any? { |name| name.start_with?(bare) }

      # An already proposed Name is one the review leaves unticked.
      kind = proposed_name ? :format : name_kind(bare)
      difference(@template.name_field, read, observation.name&.text_name,
                 kind, weight: NAME_WEIGHT)
    end

    def name_read = @extract.value_for(@template.name_field).to_s.strip

    # A read naming something within what was proposed (a species of
    # the proposed genus) adds to it.
    def name_kind(bare)
      return :adds if observation.name.nil? || observation.name.unknown?
      return :adds if known_names.any? { |name| bare.start_with?(name) }

      :differs
    end

    # "Russula sp." proposes Russula; "cf." and "aff." hedge the Name
    # that follows.
    def bare_name(text)
      loose(text.sub(/\s+spp?\.?\z/i, "").
        sub(/\A(?:cf\.?|aff\.?|genus)\s+/i, "").
        sub(/\s+(?:cf|aff)\.?\s+/i, " "))
    end

    # The Observation's Names and their synonyms: a slip may use an
    # older name for what was proposed.
    def known_names = proposed_names.flat_map { |name| name_forms(name) }.uniq

    def proposed_names
      [observation.name, *observation.namings.map(&:name)].compact.uniq
    end

    def name_forms(name)
      [name, *name.synonyms].map { |each| loose(each.text_name) }.uniq
    end

    # "rubissimus" and "rubissima", "ruber" and "rubra": an epithet
    # agrees with its genus, and a slip may use the other gender.
    def same_but_ending?(was, read)
      stems = [was, read].map { |text| text.sub(LATIN_ENDING, "") }
      was != read && stems.first == stems.last && stems.first.length > 5
    end

    def difference(field, read, current, kind, weight: nil)
      weight ||= weight_for(@template.fields[field])
      points = weight * KIND_FACTORS[kind] *
               CONFIDENCE_FACTORS[@extract.confidence_for(field)]
      Difference.new(field:, kind:, read:, current:, points:)
    end

    def weight_for(target)
      return IDENTIFIER_WEIGHT if identifier?(target)
      return TARGET_WEIGHTS[target] if TARGET_WEIGHTS.key?(target)
      return ID_NOTES_WEIGHT if target.to_s.start_with?("notes.Field_Slip_ID")

      NOTES_WEIGHT
    end
  end
end
