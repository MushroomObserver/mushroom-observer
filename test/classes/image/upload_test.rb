# frozen_string_literal: true

require("test_helper")

class Image::UploadTest < UnitTestCase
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
      Image::Upload.create(
        { file: file, user: @user, when: Time.zone.now,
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
        result = Image::Upload.create({})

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
          result = Image::Upload.create({})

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
          Image::Upload.create({}, url: "http://example.com/x.jpg")
        end
      end
    end

    assert(result.success?)
    assert_equal("http://example.com/x.jpg", called_with)
  end

  def test_save_and_process_forwards_strip_and_cleans_up
    image = images(:disconnected_coprinus_comatus_image)
    seen_strip = nil
    cleaned_up = false
    image.define_singleton_method(:process_image) do |strip: false|
      seen_strip = strip
      true
    end
    image.define_singleton_method(:clean_up) { cleaned_up = true }

    success = image.stub(:save, true) do
      Image::Upload.save_and_process(image, strip: true)
    end

    assert(success)
    assert_equal(true, seen_strip)
    assert(cleaned_up)
  end

  def test_save_and_process_returns_false_when_save_fails
    image = images(:disconnected_coprinus_comatus_image)
    image.define_singleton_method(:clean_up) { nil }

    success = image.stub(:save, false) do
      Image::Upload.save_and_process(image)
    end

    assert_not(success)
  end

  def test_attributes_from_copyright_params
    license = licenses(:ccnc25)
    args = {
      file: "file-stand-in",
      copyright_holder: "Jane Doe",
      "when(1i)" => "2020", "when(2i)" => "1", "when(3i)" => "1",
      license_id: license.id,
      notes: "Some notes"
    }

    attrs = Image::Upload.attributes_from_copyright_params(args, user: @user)

    assert_equal(
      { user: @user, file: "file-stand-in", copyright_holder: "Jane Doe",
        when: Date.new(2020, 1, 1), license: license, notes: "Some notes" },
      attrs
    )
  end

  def test_date_from_params
    args = { "when(1i)" => "2021", "when(2i)" => "3", "when(3i)" => "14" }

    assert_equal(Date.new(2021, 3, 14), Image::Upload.date_from_params(args))
  end

  def test_date_from_params_missing_when_key
    assert_equal(Time.zone.today, Image::Upload.date_from_params({}))
  end

  def test_date_from_params_impossible_date_falls_back_to_today
    args = { "when(1i)" => "2021", "when(2i)" => "2", "when(3i)" => "30" }

    assert_equal(Time.zone.today, Image::Upload.date_from_params(args))
  end
end
