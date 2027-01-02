# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Images::FieldSlipExtracts
  class Form::CheckNoteTest < ComponentTestCase
    def test_links_the_copies_the_number_was_likely_misread_from
      html = render_note(kind: :inat_not_linked,
                         suggestion: %w[386668182 386448183])

      assert_includes(html, :field_slip_extract_check_inat_near.l)
      %w[386668182 386448183].each do |number|
        assert_html(html, "a[href='#{Inat::Constants::SITE}/observations/" \
                          "#{number}']", text: number)
      end
    end

    def test_a_note_with_no_suggestion_links_nothing
      html = render_note(kind: :not_a_code, suggestion: nil)

      assert_html(html, "small", text: :field_slip_extract_check_not_a_code.l)
      assert_no_html(html, "a")
    end

    private

    def render_note(kind:, suggestion:)
      render(Form::CheckNote.new(
               problem: FieldSlip::ReadChecks::Problem.new(
                 field: "Other Codes", kind:, suggestion:
               )
             ))
    end
  end
end
