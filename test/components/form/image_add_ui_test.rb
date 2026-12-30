# frozen_string_literal: true

require("test_helper")

class Components::Form::ImageAddUITest < ComponentTestCase
  def test_new_observation_carousel_mode
    html = render_add_ui(Observation.new,
                         upload_controller: "form-images--observation")

    assert_html(html,
                "input[type='file'][multiple][aria-label='#{
                  :image_attachment_upload.l}']")
    assert_html(html,
                "input[type='file'][capture='environment']" \
                "[aria-label='#{:take_photo.l}']")
    assert_html(html, "span", text: :or.l)
    assert_html(html, "a", text: :image_attachment_reuse.l)
    assert_html(
      html,
      "a[data-action='click->form-images--reuse-panel#open:prevent']" \
      "[href$='target_type=Observation']"
    )
  end

  def test_existing_glossary_term_reuse_trigger_includes_target_id
    term = glossary_terms(:plane_glossary_term)
    html = render_add_ui(term, upload_controller: "form-images--glossary-term")

    assert_html(
      html,
      "a[href$='target_id=#{term.id}&target_type=GlossaryTerm']"
    )
  end

  # Single-slot mode (Project/Profile): select isn't `multiple`, and
  # both fields share one `name=` -- whichever holds a file is what
  # Images::Uploadable reads.
  def test_single_slot_mode_shares_one_field_name
    user = users(:rolf)
    html = render_add_ui(user, upload_controller: "image-attachment",
                               record_param: "user")

    assert_html(html,
                "input[type='file'][name='user[image][file]']" \
                ":not([multiple])")
    assert_html(html,
                "input[type='file'][capture='environment']" \
                "[name='user[image][file]']")
    assert_html(
      html,
      "a[href$='target_id=#{user.id}&target_type=User']"
    )
  end

  def test_centered
    html = render_add_ui(Project.new, upload_controller: "image-attachment",
                                      centered: true)

    assert_html(html, ".justify-content-center")
  end

  private

  def render_add_ui(target, **)
    render(Components::Form::ImageAddUI.new(target: target, **))
  end
end
