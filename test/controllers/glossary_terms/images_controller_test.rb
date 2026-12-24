# frozen_string_literal: true

require("test_helper")

module GlossaryTerms
  class ImagesControllerTest < FunctionalTestCase
    def test_create_uploads_and_attaches_image
      term = glossary_terms(:no_images_glossary_term)
      assert_empty(term.images)
      license = licenses(:ccnc25)

      login
      assert_difference("Image.count", 1) do
        post(:create, params: { glossary_term_id: term.id,
                                image: image_upload_params(
                                  copyright_holder: "Someone Else",
                                  copyright_year: 2020,
                                  license_id: license.id
                                ) },
                      format: :turbo_stream)
      end

      assert_response(:success)
      term.reload
      assert_equal(1, term.images.count)
      assert_equal(term.images.first, term.thumb_image)
      assert_equal("Someone Else", term.images.first.copyright_holder)
      assert_equal(2020, term.images.first.when.year)
      assert_equal(license, term.images.first.license)
      assert_select(
        "turbo-stream[action='replace'][target='#{gallery_id}']"
      )
      assert_select(
        "input[type='radio'][value='#{term.images.first.id}']"
      )
    end

    def test_create_without_image_param_does_not_raise
      term = glossary_terms(:no_images_glossary_term)

      login
      assert_no_difference("Image.count") do
        post(:create, params: { glossary_term_id: term.id },
                      format: :turbo_stream)
      end

      assert_response(:success)
      assert_empty(term.reload.images)
    end

    def test_create_requires_login
      term = glossary_terms(:no_images_glossary_term)

      post(:create, params: { glossary_term_id: term.id,
                              image: image_upload_params })

      assert_response(:redirect)
    end

    def test_create_image_save_failure
      term = glossary_terms(:no_images_glossary_term)
      bad_image = images(:disconnected_coprinus_comatus_image)

      login
      bad_image.stub(:save, false) do
        Image.stub(:new, bad_image) do
          post(:create, params: { glossary_term_id: term.id,
                                  image: image_upload_params })
        end
      end

      assert_response(:success)
      assert_empty(term.reload.images)
    end

    def test_create_process_image_failure
      term = glossary_terms(:no_images_glossary_term)
      bad_image = images(:disconnected_coprinus_comatus_image)

      login
      bad_image.stub(:process_image, false) do
        Image.stub(:new, bad_image) do
          post(:create, params: { glossary_term_id: term.id,
                                  image: image_upload_params })
        end
      end

      assert_flash_error
      assert_empty(term.reload.images)
    end

    def test_destroy_detaches_image
      term = glossary_terms(:plane_glossary_term)
      image = images(:plane_image_example)
      assert(term.images.member?(image))

      login
      delete(:destroy, params: { glossary_term_id: term.id, id: image.id },
                       format: :turbo_stream)

      assert_response(:success)
      assert_flash_success
      assert_not(term.reload.images.member?(image))
      assert_select(
        "turbo-stream[action='replace'][target='#{gallery_id}']"
      )
      assert_select("input[type='radio'][value='#{image.id}']", false)
    end

    def test_destroy_reassigns_thumb_when_thumb_removed
      term = glossary_terms(:plane_glossary_term)
      thumb = term.thumb_image

      login
      delete(:destroy, params: { glossary_term_id: term.id, id: thumb.id })

      term.reload
      assert_not_equal(thumb.id, term.thumb_image_id)
    end

    def test_destroy_ignores_unattached_image
      term = glossary_terms(:plane_glossary_term)
      image = images(:conic_image)
      assert_not(term.images.member?(image))

      login
      delete(:destroy, params: { glossary_term_id: term.id, id: image.id })

      assert_response(:success)
      assert_no_flash
    end

    def test_destroy_requires_login
      term = glossary_terms(:plane_glossary_term)
      image = images(:plane_image_example)

      delete(:destroy, params: { glossary_term_id: term.id, id: image.id })

      assert_response(:redirect)
      assert(term.reload.images.member?(image))
    end

    private

    def gallery_id
      Views::Controllers::GlossaryTerms::Images::Gallery::GALLERY_ID
    end

    def upload_file
      setup_image_dirs
      file = Rails.root.join("test/images/Coprinus_comatus.jpg")
      Rack::Test::UploadedFile.new(file, "image/jpeg")
    end

    def image_upload_params(copyright_holder: "Test User",
                            copyright_year: Time.zone.now.year,
                            license_id: licenses(:ccnc25).id)
      { upload: upload_file, copyright_holder:, copyright_year:,
        license_id: }
    end
  end
end
