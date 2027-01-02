# frozen_string_literal: true

require("test_helper")

class Components::DropPasteHintTest < ComponentTestCase
  def test_renders_hint_text
    html = render(Components::DropPasteHint.new)

    # `.drop-paste-hint` is the hook mo/_form_elements.scss hides on
    # touch devices, not a cosmetic class.
    assert_html(html, ".drop-paste-hint")
    assert_includes(html, :drop_or_paste_images.l)
  end
end
