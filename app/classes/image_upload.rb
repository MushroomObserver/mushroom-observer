# frozen_string_literal: true

# Builds, saves, and processes a new Image from upload params. Shared
# by every controller that creates an Image from a raw file upload --
# Images::UploadsController, both for an orphan Image and (via
# ApplicationController#upload_image) the staged-upload-and-attach
# flow shared by GlossaryTerm/User/Project.
class ImageUpload
  Result = Struct.new(:image, :success?)

  def self.create(attributes, url: nil)
    image = Image.new(attributes)
    image.upload_from_url(url) if url.present?
    success = image.save && image.process_image
    Result.new(image, success)
  ensure
    image.try(&:clean_up)
  end
end
