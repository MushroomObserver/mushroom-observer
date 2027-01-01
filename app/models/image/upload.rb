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

    # Saves, processes, and cleans up an already-built, unsaved Image.
    def self.save_and_process(image, strip: false)
      image.save && image.process_image(strip: strip)
    ensure
      image.clean_up
    end

    # Builds Image attributes from the `when(1i/2i/3i)` + notes +
    # license_id shape shared by the turbo-upload flow
    # (Images::UploadsController) and Project/Profile's inline
    # single-image attach (Images::Uploadable).
    def self.attributes_from_copyright_params(args, user:)
      {
        user: user,
        file: args[:file],
        copyright_holder: args[:copyright_holder].to_s,
        when: date_from_params(args),
        license: resolved_license(args, user: user),
        notes: args[:notes].to_s
      }
    end

    # Falls back to the user's license when the submitted id is
    # blank or doesn't resolve -- `images.license_id` is NOT NULL, so
    # leaving this nil would crash the save instead of degrading.
    def self.resolved_license(args, user:)
      License.safe_find(args[:license_id]) || user.license
    end

    # Rails' multi-param date shape (`image[when(1i)]`), same as every
    # other date field in the app. Falls back to today on an
    # impossible combination (e.g. a day/month that doesn't exist)
    # instead of raising -- this runs from request params, some of
    # it user-typed, with no rescue further up several of its
    # callers' stacks.
    def self.date_from_params(args)
      Date.new(args["when(1i)"].to_i, args["when(2i)"].to_i,
               args["when(3i)"].to_i)
    rescue ArgumentError
      Time.zone.today
    end
  end
end
