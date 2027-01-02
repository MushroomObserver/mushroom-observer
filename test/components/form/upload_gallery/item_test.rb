# frozen_string_literal: true

require("test_helper")

module Form
  module UploadGallery
    # `Components::Form::UploadGallery::Item` no longer owns the outer
    # `<div class="item carousel-item …">` wrapper — that moved to
    # `Components::Carousel`'s `c.item(...) { … }` registration (see
    # the A-pattern refactor on PR #4560). This test covers what the
    # Item now emits: the `.row` layout with image column, form column
    # (suppressed for siblings), and control buttons.
    class ItemTest < ComponentTestCase
      def setup
        super
        @user = users(:rolf)
        @image = images(:connected_coprinus_comatus_image)
      end

      def test_renders_row_with_image_and_form_columns
        html = render_item

        assert_html(html, ".row > .col-xs-12.col-md-6 > " \
                          ".image-position > img")
        assert_html(html, ".row > .col-xs-12.col-md-6 > " \
                          ".form-panel")
      end

      # Sibling slides (cross-observation thumbnail reuse) render the
      # read-only camera-info panel -- so its location can be adopted
      # via "Use this info" (#5317) -- but suppress the editable image
      # fields and the remove button, which belong to the other
      # observation.
      def test_sibling_renders_readonly_panel_suppresses_edit_fields
        html = render_item(sibling: true)

        assert_html(html, ".form-panel #camera_info_#{@image.id}")
        assert_no_html(
          html, "textarea[name='observation[good_image][#{@image.id}][notes]']"
        )
        assert_no_html(html, ".remove_image_button")
      end

      # Set-as-thumbnail radio (`Components::ApplicationForm::ButtonStyleRadio`)
      # uses the `observation[thumb_image_id]` name so a browser-native
      # radio group across slides submits the picked id.
      def test_renders_set_as_thumbnail_radio
        html = render_item

        assert_html(html, "input[type='radio']" \
                          "[name='observation[thumb_image_id]']" \
                          "[value='#{@image.id}']")
      end

      # `obs_thumb_id` matching the image's id renders the radio as
      # `checked`.
      def test_obs_thumb_id_match_marks_radio_checked
        html = render_item(obs_thumb_id: @image.id)

        assert_html(html, "input[type='radio'][checked]" \
                          "[value='#{@image.id}']")
      end

      # Upload-status overlay (issue #5068 option 1): only rendered for
      # not-yet-created images, since only those go through the
      # JS-driven upload queue.
      def test_upload_renders_status_overlay
        html = render_item(upload: true)

        assert_html(html, ".upload-status-overlay.d-none" \
                          "[data-form-images--observation-target=" \
                          "'uploadStatus']")
      end

      def test_non_upload_omits_status_overlay
        html = render_item(upload: false)

        assert_no_html(html, ".upload-status-overlay")
      end

      private

      def render_item(image: @image, upload: false,
                      obs_thumb_id: nil, sibling: false)
        render(Components::Form::UploadGallery::Item.new(
                 user: @user,
                 image: image,
                 upload: upload,
                 obs_thumb_id: obs_thumb_id,
                 sibling: sibling
               ))
      end
    end
  end
end
