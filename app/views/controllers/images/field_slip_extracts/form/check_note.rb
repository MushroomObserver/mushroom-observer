# frozen_string_literal: true

# A read value's FieldSlip::ReadChecks problems as one short line under
# it: "384675256 out of range. 386675256 is probably intended".
module Views::Controllers::Images::FieldSlipExtracts
  class Form::CheckNote < Views::Base
    prop :problems, _Array(::FieldSlip::ReadChecks::Problem)

    def view_template
      div do
        small do
          render_inat
          render_likely
          plain(:field_slip_extract_check_not_a_code.l) if kind?(:not_a_code)
        end
      end
    end

    private

    def render_inat
      number = @problems.filter_map(&:number).first
      return unless number

      key = if kind?(:inat_out_of_range)
              :field_slip_extract_check_out_of_range
            else
              :field_slip_extract_check_not_linked
            end
      inat_link(number)
      whitespace
      plain(key.l)
    end

    def render_likely
      numbers = @problems.filter_map(&:suggestion).first
      return unless numbers

      numbers.each_with_index do |number, index|
        if index.positive?
          whitespace
          plain(:or.l)
        end
        whitespace
        inat_link(number)
      end
      whitespace
      plain(:field_slip_extract_check_probably.l)
    end

    def inat_link(number)
      Link(type: :external, content: number,
           path: "#{Inat::Constants::SITE}/observations/#{number}")
    end

    def kind?(kind) = @problems.any? { |problem| problem.kind == kind }
  end
end
