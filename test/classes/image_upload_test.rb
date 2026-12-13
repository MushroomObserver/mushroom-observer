# frozen_string_literal: true

require("test_helper")

class ImageUploadTest < UnitTestCase
  def setup
    super
    @user = users(:rolf)
  end

  def test_create_builds_saves_and_processes_a_new_image
    setup_image_dirs
    file = Rack::Test::UploadedFile.new(
      Rails.root.join("test/images/sticky.jpg").to_s, "image/jpeg"
    )

    result = File.stub(:rename, false) do
      ImageUpload.create(
        { image: file, user: @user, when: Time.zone.now,
          copyright_holder: @user.legal_name, license: @user.license }
      )
    end

    assert(result.success?)
    assert(result.image.persisted?)
  end

  def test_create_returns_unsuccessful_result_when_save_fails
    bad_image = images(:disconnected_coprinus_comatus_image)
    bad_image.stub(:save, false) do
      Image.stub(:new, bad_image) do
        result = ImageUpload.create({})

        assert_not(result.success?)
        assert_equal(bad_image, result.image)
      end
    end
  end

  def test_create_returns_unsuccessful_result_when_process_image_fails
    bad_image = images(:disconnected_coprinus_comatus_image)
    bad_image.stub(:save, true) do
      bad_image.stub(:process_image, false) do
        Image.stub(:new, bad_image) do
          result = ImageUpload.create({})

          assert_not(result.success?)
        end
      end
    end
  end

  def test_create_uploads_from_url_when_given
    image = Image.new
    called_with = nil
    image.define_singleton_method(:upload_from_url) { |url| called_with = url }

    result = image.stub(:save, true) do
      image.stub(:process_image, true) do
        Image.stub(:new, image) do
          ImageUpload.create({}, url: "http://example.com/x.jpg")
        end
      end
    end

    assert(result.success?)
    assert_equal("http://example.com/x.jpg", called_with)
  end
end
