# frozen_string_literal: true

class FieldSlip
  # The iNat numbers of a Project's iNat copies, for telling a misread
  # iNat number on a slip from the one the collector meant.
  class ProjectInatCopies
    # Too few copies say nothing about the Project's span of numbers.
    MIN_FOR_RANGE = 20
    # The outer 1% each side is left out of the span, so a stray copy
    # from another year does not widen it.
    TRIM = 0.01
    DIGITS = ("0".."9").to_a.freeze

    def initialize(project)
      @project = project
    end

    # The copies one digit away from `number` -- a digit misread, dropped
    # or added -- nearest first by value.
    def near(number)
      found = variants(number).select { |variant| numbers.include?(variant) }
      found.sort_by { |variant| (variant.to_i - number.to_i).abs }.presence
    end

    def outside?(number)
      return false if sorted.size < MIN_FOR_RANGE

      low, high = span
      !number.to_i.between?(low, high)
    end

    private

    def variants(number)
      (misread(number) + dropped(number) + added(number)).uniq
    end

    def misread(number)
      number.each_char.with_index.flat_map do |digit, index|
        (DIGITS - [digit]).map do |other|
          number.dup.tap { |copy| copy[index] = other }
        end
      end
    end

    # 38667488 for 386667488: a digit in a run is the one most often lost.
    def dropped(number)
      (0..number.size).flat_map do |index|
        DIGITS.map { |digit| number.dup.insert(index, digit) }
      end
    end

    def added(number)
      (0...number.size).map do |index|
        number.dup.tap { |copy| copy.slice!(index) }
      end
    end

    def span
      trim = (sorted.size * TRIM).floor
      [sorted[trim], sorted[-1 - trim]]
    end

    def sorted
      @sorted ||= numbers.map(&:to_i).sort
    end

    def numbers
      @numbers ||= ExternalLink.
                   where(external_site: ExternalSite.inaturalist,
                         target_type: "Observation",
                         target_id: @project.observations.select(:id)).
                   distinct.pluck(:external_id).to_set
    end
  end
end
