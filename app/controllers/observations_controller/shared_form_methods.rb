# frozen_string_literal: true

#  :section: Shared form private methods
#
#    permitted_observation_args
#    update_permitted_observation_attributes
#    permitted_observation_params
#    drop_unwanted_geolocation
#    notes_to_sym_and_compact
#    notes_param_present?
#
#    init_license_var
#    init_new_image_var
#    init_specimen_vars
#    init_specimen_vars_for_reload
#    init_project_vars
#    init_project_vars_for_reload
#    init_list_vars
#    init_list_vars_for_reload
#    save_observation
#
#    create_image_objects_and_update_bad_images
#    try_to_save_image
#    flash_successful_image_upload
#    flash_failed_image_upload
#    update_good_images
#    attach_good_images
#    strip_images!
#
#    update_projects
#    desired_change_ids
#    update_species_lists
#
module ObservationsController::SharedFormMethods
  private

  # A malformed request can send a scalar for the whole `observation`
  # param instead of the expected nested hash (`?observation=abc`).
  # Every method below assumes `params[:observation]` is either
  # absent or an ActionController::Parameters -- normalize a
  # present-but-wrong-shape value to absent so they degrade the same
  # way a missing param already does (a validation failure/redisplay,
  # not a 500 buried in whichever method first calls `.dig`/`.permit`
  # on it). Call at the top of `create`/`update`, before anything
  # else reads params[:observation].
  def normalize_observation_param
    return if params[:observation].nil? ||
              params[:observation].is_a?(ActionController::Parameters)

    params.delete(:observation)
  end

  # NOTE: potential gotcha... Any nested attributes must come last.
  def permitted_observation_args
    [:lat, :lng, :alt, :gps_hidden, :place_name, :where, :location_id,
     :is_collection_location, :when, "when(1i)", "when(2i)", "when(3i)",
     :collector, :collector_user_id, :notes, :specimen, :thumb_image_id]
  end

  def update_permitted_observation_attributes
    # Must be set before `attributes=` below: `place_name=` (see
    # HasPlaceName) reads `current_user` to decide postal vs
    # scientific parsing.
    @observation.current_user = @user
    @observation.attributes = permitted_observation_params || {}
  end

  # NOTE: call `to_h` on the permitted params if problems with nested params.
  # As of rails 5, params are an ActionController::Parameters object,
  # not a hash.
  def permitted_observation_params
    return unless params[:observation]

    drop_unwanted_geolocation(
      params[:observation].permit(permitted_observation_args).to_h
    )
  end

  # The Geolocation checkbox is the observation's own statement about
  # whether it has coordinates, but the map sits outside the section the
  # checkbox collapses, so the inputs can still hold a point the user has
  # said the observation does not have. Absent key means a caller that
  # has no such checkbox (the API), which is left alone.
  def drop_unwanted_geolocation(args)
    return args unless params[:observation].key?(:has_geolocation)
    return args if params[:observation][:has_geolocation].to_s == "1"

    args.merge("lat" => nil, "lng" => nil, "alt" => nil)
  end

  # Symbolize keys and drop blank values -- except a blank on a key some
  # occurrence sibling holds, which is a deliberate suppression of the
  # otherwise-inherited value on the primary's show page
  # (Occurrence#merged_notes) and so must be stored, not compacted.
  # Also avoids param permitting issues.
  def notes_to_sym_and_compact
    return Observation.no_notes unless notes_param_present?

    notes = NotesHash.from_params(params[:observation][:notes]).to_h
    # Collector has its own column; never let it live in notes (#4211).
    notes.delete(:Collector)
    suppressible = suppressible_notes_keys
    notes.reject! do |key, value|
      value.blank? && suppressible.exclude?(key)
    end
    notes
  end

  # Keys where a blank value means "suppress the inherited value" rather
  # than "delete" -- the sibling keys of a primary in a multi-member
  # occurrence. Empty for creates and non-primary/non-occurrence edits.
  def suppressible_notes_keys
    return Set.new unless @observation&.shows_merged_notes?

    @observation.occurrence.sibling_note_keys.to_set
  end

  def notes_param_present?
    params.dig(:observation, :notes).present?
  end

  def init_license_var
    @licenses = License.available_names_and_ids(@user.license)
  end

  # Initialize image for the dynamic image form at the bottom.
  def init_new_image_var(default_date)
    @new_image = Image.new(when: default_date, license: @user.license,
                           copyright_holder: @user.legal_name)
  end

  def init_specimen_vars
    # The form submits the collector nested (params[:observation]
    # [:collector]); the field-slip redirect to `new` carries it
    # top-level. Check nested first so a failed create re-render keeps
    # the user-entered collector instead of falling back to legal_name.
    @collectors_name   = params.dig(:observation, :collector).presence ||
                         params[:collector].presence || @user.legal_name
    @collectors_number = ""
    @herbarium_name    = @user.preferred_herbarium_name
    @herbarium_id      = @user.preferred_herbarium&.id
    @accession_number  = ""
  end

  def init_specimen_vars_for_reload
    init_specimen_vars
    col_params = collection_number_params
    if col_params
      @collectors_name   = col_params[:name]
      @collectors_number = col_params[:number]
    end
    herb_params = herbarium_record_params
    return unless herb_params

    @herbarium_name   = herb_params[:herbarium_name]
    @herbarium_id     = safe_integer(herb_params[:herbarium_id])
    @accession_number = herb_params[:accession_number]
  end

  # `user_group: :users` (not just `:user_group`) -- the projects form's
  # per-checkbox `Project#user_can_change_membership?` reads `member?`,
  # which is `user_group.users.member?(user)`. Without the deeper
  # preload that's a fresh query per checkbox (#5103).
  def init_project_vars
    @projects = @user.projects_member(order: :title,
                                      include: { user_group: :users })
  end

  # Failure-reload path: capture the user's just-submitted project_ids
  # for the form to render checked. We CAN'T set
  # `@observation.project_ids = submitted` — that would instantly
  # commit join-table changes on a persisted record (Rails
  # `*_ids=` setter is INSERT/DELETE on the join table immediately),
  # even though the save itself failed.
  def init_project_vars_for_reload
    @observation.projects.each do |proj|
      @projects << proj unless @projects.include?(proj)
    end
    @submitted_project_ids =
      params.permit(observation: { project_ids: [] }).
      dig(:observation, :project_ids)
  end

  def init_list_vars
    @lists = @user.all_editable_species_lists.sort_by(&:title)
  end

  def init_list_vars_for_reload
    init_list_vars
    @lists = @lists.union(@observation.species_lists)
    @submitted_list_ids =
      params.permit(observation: { species_list_ids: [] }).
      dig(:observation, :species_list_ids)
  end

  # Save observation now that everything is created successfully.
  def save_observation
    return true if @observation.save

    flash_error(:runtime_no_save_observation.t)
    flash_object_errors(@observation)
    false
  end

  ##############################################################################

  # Attempt to upload any images.  We will attach them to the observation
  # later, assuming we can create it.  Problem is if anything goes wrong, we
  # cannot repopulate the image forms (security issue associated with giving
  # file upload fields default values).  So we need to do this immediately,
  # even if observation creation fails.  Keep a list of images we've uploaded
  # successfully in @good_images (stored in hidden form field).
  #
  # INPUT: params[:observation][:image], observation, good_images (and @user)
  # OUTPUT: list of images we couldn't create
  #
  def create_image_objects_and_update_bad_images
    @bad_images = []
    # can't do each_with_index here because it's ActionController::Parameters
    params.dig(:observation, :image)&.each do |idx, args|
      next if (upload = args[:image]).blank?

      if upload.respond_to?(:original_filename)
        name = upload.original_filename.force_encoding("utf-8")
      end
      image = Image.new(args.permit(permitted_image_args))
      image.created_at = Time.zone.now
      image.updated_at = image.created_at
      # If image.when is 1950 it means user never saw the form
      # field, so we should use default instead.
      image.when = @observation.when if image.when.year == 1950
      image.user = @user
      try_to_save_image(idx.to_i, image, name)
    end
    @observation.thumb_image_id = nil if @observation.thumb_image_id&.<= 0
    @bad_images
  end

  # Try to save a single image.  If successful, add it to good_images.
  def try_to_save_image(idx, image, name)
    if Image::Upload.save_and_process(image, strip: @observation.gps_hidden)
      flash_successful_image_upload(idx, image)
    else
      flash_failed_image_upload(image, name)
    end
  end

  def flash_successful_image_upload(idx, image)
    name = image.original_name
    name = "##{image.id}" if name.empty?
    flash_notice(:runtime_image_uploaded.t(name: name))
    @good_images.push(image)
    return unless @observation.thumb_image_id == -idx

    @observation.thumb_image_id = image.id
  end

  # `image.persisted?` tells a save failure (no extra notice, just
  # the save errors) from a process_image failure (the extra notice
  # below, plus process_image's errors) -- Image::Upload#save_and_
  # process collapses both into one boolean.
  def flash_failed_image_upload(image, name)
    if image.persisted?
      name_str = name ? "'#{name}'" : "##{image.id}"
      flash_notice(:runtime_no_upload_image.t(name: name_str))
    end
    @bad_images.push(image)
    flash_object_errors(image)
  end

  # List of images that we've successfully uploaded, but which haven't been
  # attached to the observation yet.  Also supports some mininal editing.
  # INPUT: params[:observation][:good_image_ids],
  #        params[:observation][:good_image]
  # OUTPUT: list of images

  def update_good_images
    # Get list of images first.
    good_image_ids = params.dig(:observation, :good_image_ids) || ""
    @good_images = good_image_ids.split.filter_map do |id|
      Image.safe_find(id.to_i)
    end

    # Now check for edits.
    @good_images.map do |image|
      next unless permission?(image)

      args = params.dig(:observation, :good_image, image.id.to_s)
      next unless args

      image.current_user = @user
      image.attributes = args.permit(permitted_image_args)
      next unless image.when_changed? ||
                  image.notes_changed? ||
                  image.copyright_holder_changed? ||
                  image.license_id_changed? ||
                  image.original_name_changed?

      image.updated_at = Time.zone.now
      if image.save
        flash_notice(:runtime_image_updated_notes.t(id: image.id))
      else
        flash_object_errors(image)
      end
    end
  end

  # DB-only data for the edit page's initial render -- deliberately
  # does NOT call Image#read_exif_geocode here. That read shells out
  # to exiftool (locally or, for a transferred image, after fetching
  # the original over HTTP) and used to run for every image before the
  # page could render; one slow or unreachable image host hung the
  # whole request (#5369). GPS/date from EXIF now loads lazily per
  # image -- see Components::Form::CameraInfo and EXIFGeocodeJob.
  def get_exif_data(images)
    data = {}
    images.each do |image|
      next unless image

      data[image.id] = {
        lat: nil,
        lng: nil,
        alt: nil,
        date: image.when&.strftime("%d-%B-%Y"),
        file_name: image.original_name,
        file_size: nil
      }
    end
    data
  end

  # Now that the observation has been successfully created, we can attach
  # any images that were uploaded earlier
  def attach_good_images
    return unless @good_images

    @good_images.each do |image|
      next if @observation.image_ids.include?(image.id)

      @observation.add_image(image)
      image.current_user = @user
      image.log_create_for(@observation)
    end
  end

  def strip_images!
    @observation.images.each do |img|
      error = img.strip_gps!
      flash_error(:runtime_failed_to_strip_gps.t(msg: error)) if error
    end
  end

  ##############################################################################

  # `submitted_ids` is `observation[project_ids][]` -- the projects
  # the user wants the obs attached to. Only `@user.projects_member`
  # projects are toggled; non-member projects the obs belongs to are
  # preserved by omission.
  #
  # Compares id arrays (one lightweight `project_ids` query) rather
  # than loading every member project's `observations` to run
  # `@observation.projects.include?` per project -- for a user in
  # hundreds of projects that eager load dominated the request. Only
  # the ids whose membership changed get touched.
  def update_projects
    submitted_ids =
      params.permit(observation: { project_ids: [] }).
      dig(:observation, :project_ids)
    return unless submitted_ids

    desired = submitted_ids.compact_blank.map(&:to_i)
    member_projects = @user.projects_member
    # A project id on the observation the user isn't a member of (e.g.
    # an admin added it, or the user has since left) has no checkbox
    # to submit it in `desired`. Intersecting keeps such ids out of
    # the diff, so they don't mark the request "changed" and defeat
    # the empty-diff return below.
    current = @observation.project_ids & member_projects.map(&:id)
    changed_ids = desired_change_ids(desired, current)
    return if changed_ids.empty?

    member_projects.each do |project|
      next unless changed_ids.include?(project.id)

      if desired.include?(project.id)
        project.add_observation(@observation)
        name_flash_for_project(@observation.name, project)
      else
        flash_project_removal(project, project.remove_observation(@observation))
      end
    end
  end

  # Ids that differ between `desired` and `current` -- the membership
  # changes that still need to happen.
  def desired_change_ids(desired, current)
    (desired - current) | (current - desired)
  end

  # Unchecking one box can move up to Occurrence::MAX_OBSERVATIONS
  # observations, since an occurrence's members share one project
  # membership. Say how many rather than letting the rest go unmentioned.
  def flash_project_removal(project, removed)
    if removed.size > 1
      flash_notice(:removed_from_project_with_siblings.t(
                     count: removed.size, project: project.title
                   ))
    else
      flash_notice(:removed_from_project.t(object: :observation,
                                           project: project.title))
    end
  end

  # See `update_projects` -- same id-set comparison, same reason: a
  # user editable on hundreds of species lists no longer means loading
  # hundreds of lists' `observations` (#5245).
  def update_species_lists
    submitted_ids =
      params.permit(observation: { species_list_ids: [] }).
      dig(:observation, :species_list_ids)
    return unless submitted_ids

    desired = submitted_ids.compact_blank.map(&:to_i)
    # A species-list id on the observation the user can't edit (e.g. a
    # list shared into a project the user has since left) has no
    # checkbox to submit it in `desired`. Scope the "current" side to
    # the editable subset of the observation's ids, not the user's
    # full editable-lists set, so such an id doesn't mark the request
    # "changed" and defeat the empty-diff return below.
    current = @user.all_editable_species_lists.
              where(id: @observation.species_list_ids).pluck(:id)
    changed_ids = desired_change_ids(desired, current)
    return if changed_ids.empty?

    @user.all_editable_species_lists.where(id: changed_ids).find_each do |list|
      if desired.include?(list.id)
        list.add_observation(@observation)
        flash_notice(:added_to_list.t(list: list.title))
      else
        list.remove_observation(@observation)
        flash_notice(:removed_from_list.t(list: list.title))
      end
    end
  end
end
