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
          "when(3i)" => "27", "when(2i)" => "11", "when(1i)" => "2014",
          copyright_holder: copyright_holder,
          notes: notes,
          file: file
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
          "when(3i)" => "27", "when(2i)" => "11", "when(1i)" => "2014",
          original_name: "Coprinus_comatus.jpg",
          file: file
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
  end
end
