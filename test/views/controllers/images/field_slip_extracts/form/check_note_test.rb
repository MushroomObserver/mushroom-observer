# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Images::FieldSlipExtracts
  class Form::CheckNoteTest < ComponentTestCase
    def test_out_of_range_with_the_likely_copies_linked
      html = render_note(
        problem(:inat_not_linked, suggestion: %w[386675256 386675257]),
        problem(:inat_out_of_range)
      )

      note = Nokogiri::HTML(html).at_css("small").text.squish
      assert_equal(
        "384675256 #{:field_slip_extract_check_out_of_range.l} " \
        "386675256 #{:or.l} 386675257 " \
        "#{:field_slip_extract_check_probably.l}", note
      )
      %w[384675256 386675256 386675257].each do |number|
        assert_html(html, "a[href='#{Inat::Constants::SITE}/observations/" \
                          "#{number}']", text: number)
      end
    end

    def test_an_unlinked_number_in_range_is_linked
      html = render_note(problem(:inat_not_linked))

      assert_html(html, "small",
                  text: "384675256 #{:field_slip_extract_check_not_linked.l}")
      assert_html(html, "a[href='#{Inat::Constants::SITE}/observations/" \
                        "384675256']")
    end

    def test_a_code_with_no_digits
      html = render_note(problem(:not_a_code, number: nil))

      assert_html(html, "small", text: :field_slip_extract_check_not_a_code.l)
    end

    private

    def problem(kind, suggestion: nil, number: "384675256")
      FieldSlip::ReadChecks::Problem.new(field: "Other Codes", kind:,
                                         suggestion:, number:)
    end

    def render_note(*problems)
      render(Form::CheckNote.new(problems:))
    end
  end
end
