# frozen_string_literal: true

# A FieldSlip::ReadChecks problem, shown under the read value it is
# about, with the iNat copies the number was likely misread from.
module Views::Controllers::Images::FieldSlipExtracts
  class Form::CheckNote < Views::Base
    prop :problem, ::FieldSlip::ReadChecks::Problem
    # What the slip read, when the value shown is the likely copy.
    prop :read_as, _Nilable(String), default: nil

    def view_template
      div(class: "text-danger") do
        small do
          plain(:"field_slip_extract_check_#{@problem.kind}".l)
          render_near_numbers if @problem.suggestion
          render_read_as if @read_as && @problem.suggestion
        end
      end
    end

    private

    def render_read_as
      whitespace
      plain(:field_slip_extract_check_read_as.l(value: @read_as))
    end

    def render_near_numbers
      whitespace
      plain(:field_slip_extract_check_inat_near.l)
      @problem.suggestion.each do |number|
        whitespace
        Link(type: :external, content: number,
             path: "#{Inat::Constants::SITE}/observations/#{number}")
      end
    end
  end
end
