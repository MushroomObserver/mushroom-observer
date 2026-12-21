# frozen_string_literal: true

require("test_helper")

class ProgressBarTest < ComponentTestCase
  def test_segments_in_order
    html = render(Components::ProgressBar.new(
                    segments: [[60.5, :success], [25, :danger]],
                    class: "extra", aria_hidden: "true"
                  ))

    assert_html(html, ".progress.extra[aria-hidden='true']")
    assert_html(html, ".progress > .progress-bar-success:first-child" \
                      "[style='width: 60.5%']")
    assert_html(html, ".progress > .progress-bar-danger:last-child" \
                      "[style='width: 25%']")
  end

  def test_rejects_an_unknown_level
    assert_raises(Literal::TypeError) do
      Components::ProgressBar.new(segments: [[10, :purple]])
    end
  end
end
