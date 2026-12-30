# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Observations
  class Form::UploadTest < ComponentTestCase
    def setup
      super
      @user = users(:rolf)
    end

    def test_new_record_renders_select_and_reuse_controls
      html = render_upload(Observation.new)

      assert_html(html, "input[type='file']")
      assert_html(html,
                  "input[type='hidden'][name='observation[good_image_ids]']")
      assert_html(
        html,
        "input[type='hidden'][name='observation[reused_image_ids]']"
      )
      assert_html(html, "a", text: :image_attachment_reuse.l)
      assert_html(
        html,
        "a[data-action='modal-toggle#showModal:prevent']" \
        "[data-modal-toggle-always-fresh-value]" \
        "[href$='target_type=Observation']"
      )
    end

    def test_existing_record_reuse_link_includes_target_id
      obs = observations(:minimal_unknown_obs)
      html = render_upload(obs)

      assert_html(
        html,
        "a[href$='target_id=#{obs.id}&target_type=Observation']"
      )
    end

    def test_good_image_ids_field_lists_good_images
      obs = observations(:minimal_unknown_obs)
      images = [images(:in_situ_image), images(:turned_over_image)]
      html = render_upload(obs, good_images: images)

      assert_html(
        html,
        "input[name='observation[good_image_ids]']" \
        "[value='#{images.map(&:id).join(" ")}']"
      )
    end

    private

    def render_upload(observation, good_images: [])
      form = Views::Controllers::Observations::Form.new(
        observation, user: @user
      )
      render(Form::Upload.new(form: form, good_images: good_images,
                              observation: observation))
    end
  end
end
