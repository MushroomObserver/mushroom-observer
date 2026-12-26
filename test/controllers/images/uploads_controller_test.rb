# frozen_string_literal: true

require("test_helper")

module Images
  class UploadsControllerTest < FunctionalTestCase
    def test_upload_image
      # Arrange
      setup_image_dirs
      login("dick")
      file = Rack::Test::UploadedFile.new(
        Rails.root.join("test/images/Coprinus_comatus.jpg").to_s, "image/jpeg"
      )
      copyright_holder = "Douglas Smith"
      notes = "Some notes."

      params = {
        image: {
          when: { "3i" => "27", "2i" => "11", "1i" => "2014" },
          copyright_holder: copyright_holder,
          notes: notes,
          upload: file
        }
      }

      # Act
      File.stub(:rename, false) do
        post(:create, params: params)
      end
      @json_response = JSON.parse(@response.body)

      # Assert
      assert_response(:success)
      assert_not_equal(0, @json_response["id"])
      assert_equal(copyright_holder, @json_response["copyright_holder"])
      assert_equal(notes, @json_response["notes"])
      assert_equal("2014-11-27", @json_response["when"])
    end

    # dick (used above) keeps keep_filenames at its "toss" default, so
    # original_name always comes back nil for him -- mary's account
    # keeps filenames, exercising the other branch.
    def test_upload_image_keeps_original_name_when_user_keeps_filenames
      setup_image_dirs
      login("mary")
      file = Rack::Test::UploadedFile.new(
        Rails.root.join("test/images/Coprinus_comatus.jpg").to_s, "image/jpeg"
      )

      params = {
        image: {
          when: { "3i" => "27", "2i" => "11", "1i" => "2014" },
          original_name: "Coprinus_comatus.jpg",
          upload: file
        }
      }

      File.stub(:rename, false) do
        post(:create, params: params)
      end
      json = JSON.parse(@response.body)

      assert_response(:success)
      assert_equal("Coprinus_comatus.jpg", json["original_name"])
    end

    def test_create_without_image_param_does_not_crash
      login("dick")

      Rails.logger.stub(:error, nil) do
        post(:create, params: {})
      end

      assert_response(:internal_server_error)
    end

    ##########################################################################
    # Build-and-attach (target_type/target_id present)

    def test_create_and_attach_uploads_and_attaches_to_glossary_term
      term = glossary_terms(:no_images_glossary_term)
      assert_empty(term.images)
      license = licenses(:ccnc25)

      login
      assert_difference("Image.count", 1) do
        post(:create, params: staged_params(
          target_type: "GlossaryTerm", target_id: term.id,
          copyright_holder: "Someone Else",
          copyright_year: 2020, license_id: license.id
        ))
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
    end

    def test_create_and_attach_to_profile
      user = users(:dick)
      assert_nil(user.image)
      license = licenses(:ccnc25)

      login(user.login)
      assert_difference("Image.count", 1) do
        post(:create, params: staged_params(
          target_type: "User", target_id: user.id,
          copyright_holder: "Someone Else",
          copyright_year: 2003, license_id: license.id
        ))
      end

      assert_response(:success)
      user.reload
      assert_equal(Image.last, user.image)
      assert_equal("Someone Else", user.image.copyright_holder)
      assert_equal(2003, user.image.when.year)
      assert_equal(license, user.image.license)
      assert_select(
        "turbo-stream[action='replace'][target='#{profile_current_image_id}']"
      )
    end

    def test_create_and_attach_to_project
      project = projects(:empty_project)
      assert_nil(project.image)
      license = licenses(:ccnc25)

      login("mary")
      assert_difference("Image.count", 1) do
        post(:create, params: staged_params(
          target_type: "Project", target_id: project.id,
          copyright_holder: "Someone Else",
          copyright_year: 2023, license_id: license.id
        ))
      end

      assert_response(:success)
      project.reload
      assert_equal(Image.last, project.image)
      assert_equal("Someone Else", project.image.copyright_holder)
      assert_equal(2023, project.image.when.year)
      assert_equal(license, project.image.license)
      assert_select(
        "turbo-stream[action='replace'][target='#{project_current_image_id}']"
      )
    end

    def test_create_and_attach_to_project_process_image_failure
      project = projects(:empty_project)
      num_images = Image.count
      bad_image = images(:peltigera_image)

      login("mary")
      bad_image.stub(:process_image, false) do
        Image.stub(:new, bad_image) do
          post(:create, params: staged_params(target_type: "Project",
                                              target_id: project.id))
        end
      end

      assert_equal(num_images, Image.count)
      assert_nil(project.reload.image)
    end

    def test_create_and_attach_to_project_save_failure
      project = projects(:empty_project)
      num_images = Image.count
      bad_image = images(:peltigera_image)

      login("mary")
      bad_image.stub(:save, false) do
        Image.stub(:new, bad_image) do
          post(:create, params: staged_params(target_type: "Project",
                                              target_id: project.id))
        end
      end

      assert_equal(num_images, Image.count)
      assert_nil(project.reload.image)
    end

    def test_create_and_attach_without_image_param_does_not_raise
      term = glossary_terms(:no_images_glossary_term)

      login
      assert_no_difference("Image.count") do
        post(:create, params: { target_type: "GlossaryTerm",
                                target_id: term.id })
      end

      assert_response(:success)
      assert_empty(term.reload.images)
    end

    def test_create_and_attach_requires_login
      term = glossary_terms(:no_images_glossary_term)

      post(:create, params: staged_params(target_type: "GlossaryTerm",
                                          target_id: term.id))

      assert_response(:redirect)
    end

    def test_create_and_attach_image_save_failure
      term = glossary_terms(:no_images_glossary_term)
      bad_image = images(:disconnected_coprinus_comatus_image)

      login
      bad_image.stub(:save, false) do
        Image.stub(:new, bad_image) do
          post(:create, params: staged_params(target_type: "GlossaryTerm",
                                              target_id: term.id))
        end
      end

      assert_response(:success)
      assert_empty(term.reload.images)
    end

    def test_create_and_attach_process_image_failure
      term = glossary_terms(:no_images_glossary_term)
      bad_image = images(:disconnected_coprinus_comatus_image)

      login
      bad_image.stub(:process_image, false) do
        Image.stub(:new, bad_image) do
          post(:create, params: staged_params(target_type: "GlossaryTerm",
                                              target_id: term.id))
        end
      end

      assert_flash_error
      assert_empty(term.reload.images)
    end

    def test_create_and_attach_reports_attach_failure
      glossary_term = glossary_terms(:convex_glossary_term)

      login("mary")
      glossary_term.stub(:save, false) do
        GlossaryTerm.stub(:show_includes, GlossaryTerm) do
          GlossaryTerm.stub(:find_by, glossary_term) do
            post(:create, params: staged_params(
              target_type: "GlossaryTerm",
              target_id: glossary_term.id
            ))
          end
        end
      end

      assert_flash_error
    end

    private

    def gallery_id
      Views::Controllers::GlossaryTerms::Images::Gallery::GALLERY_ID
    end

    def profile_current_image_id
      Views::Controllers::Account::Profile::CurrentImage::TARGET_ID
    end

    def project_current_image_id
      Views::Controllers::Projects::CurrentImage::TARGET_ID
    end

    def upload_file
      setup_image_dirs
      file = Rails.root.join("test/images/Coprinus_comatus.jpg")
      Rack::Test::UploadedFile.new(file, "image/jpeg")
    end

    def staged_params(target_type:, target_id:,
                      copyright_holder: "Test User",
                      copyright_year: Time.zone.now.year,
                      license_id: licenses(:ccnc25).id)
      {
        target_type: target_type, target_id: target_id,
        image: { upload: upload_file, copyright_holder: copyright_holder,
                 copyright_year: copyright_year, license_id: license_id }
      }
    end
  end
end
