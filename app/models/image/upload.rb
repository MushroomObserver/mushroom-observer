# frozen_string_literal: true

class Image
  # Builds, saves, and processes a new Image from upload params. Shared
  # by every controller that creates an Image from a raw file upload --
  # Images::UploadsController, both for an Image with no target yet and
  # (via ApplicationController#upload_image) the turbo-upload-and-
  # attach flow shared by GlossaryTerm/User/Project.
  class Upload
    Result = Struct.new(:image, :success?)

    def self.create(attributes, url: nil, strip: false)
      image = Image.new(attributes)
      image.upload_from_url(url) if url.present?
      Result.new(image, save_and_process(image, strip: strip))
    end

    # Save + process (+ clean up afterward) an already-built, unsaved
    # Image -- shared by `.create` above and Observation's multi-image
    # upload (ObservationsController::SharedFormMethods
    # #try_to_save_image), whose Image comes from a different param
    # shape (full date + notes, not copyright_year + license_id), so
    # only this save/process step is shared, not the attribute build.
    def self.save_and_process(image, strip: false)
      image.save && image.process_image(strip: strip)
    ensure
      image.clean_up
    end

    # Builds Image attributes from the copyright_year/license_id shape
    # shared by the turbo-upload flow (Images::UploadsController) and
    # the inline new-record flow (a new Project/GlossaryTerm's create
    # submission).
    def self.attributes_from_copyright_params(args, user:)
      {
        user: user,
        image: args[:upload],
        copyright_holder: args[:copyright_holder].to_s,
        when: Date.new(args[:copyright_year].to_i, 1, 1),
        license: License.safe_find(args[:license_id])
      }
    end
  end
end
