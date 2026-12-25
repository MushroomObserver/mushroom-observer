# frozen_string_literal: true

module Images
  # Build-or-find the Image for a brand new record's create
  # submission (a new Project/GlossaryTerm -- no id yet for the
  # turbo-upload/reuse flows to attach against). The selected file
  # submits as a plain part of the same create request instead;
  # included by GlossaryTermsController and
  # ProjectsController::Creation, each of which has a distinct attach
  # step (the association shape differs per model).
  module Uploadable
    extend ActiveSupport::Concern

    private

    # `record_param` is the owning model's top-level params key (e.g.
    # :project, :glossary_term). Memoized so the attach step and a
    # failed-submission reload (which carries the id forward) share
    # one build.
    def new_attached_image(record_param)
      return @new_attached_image if defined?(@new_attached_image)

      @new_attached_image = build_or_find_new_attached_image(record_param)
    end

    def build_or_find_new_attached_image(record_param)
      args = params[record_param][:image] || {}
      return find_existing_new_attached_image(record_param) if
        args[:upload].blank?

      result = Image::Upload.create(
        Image::Upload.attributes_from_copyright_params(args, user: @user)
      )
      flash_object_errors(result.image) unless result.success?
      result.success? ? result.image : nil
    end

    def find_existing_new_attached_image(record_param)
      image_id = params[record_param][:new_image_id].presence
      image_id && Image.safe_find(image_id)
    end
  end
end
