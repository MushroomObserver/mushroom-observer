# frozen_string_literal: true

# create and edit Glossary terms
class GlossaryTermsController < ApplicationController
  include Images::GoodImagesUpdatable

  self.create_button_in_rubric = true

  before_action :login_required, except: [:index, :show]
  before_action :store_location, except: [:create, :update, :destroy]

  ##############################################################################
  # INDEX
  #
  def index
    build_index_with_query
  end

  private

  # Phlex action template — explicit render per the conversion rule.
  def render_index_view
    render(Views::Controllers::GlossaryTerms::Index.new(
             query: @query, pagination_data: @pagination_data,
             objects: @objects
           ))
  end

  def index_display_opts(opts, _query)
    { letters: true,
      num_per_page: 50,
      include: { thumb_image: :image_votes } }.merge(opts)
  end

  public

  ##############################################################################

  def show
    return unless find_glossary_term!

    @canonical_url = glossary_term_url
    @layout = calc_layout_params
    @other_images = @glossary_term.other_images.order(vote_cache: :desc)
    @versions = @glossary_term.versions.to_a
    render(Views::Controllers::GlossaryTerms::Show.new(
             glossary_term: @glossary_term,
             other_images: @other_images.to_a,
             versions: @versions.to_a
           ))
  end

  # ---------- Actions to Display forms -- (new, edit, etc.) -------------------

  def new
    @glossary_term = GlossaryTerm.new
    render_new_view
  end

  def edit
    return unless find_glossary_term!

    if @glossary_term.locked? && !in_admin_mode?
      flash_error(:edit_glossary_term_not_allowed.t)
      redirect_to(glossary_term_path(@glossary_term))
      return
    end

    @good_images = @glossary_term.images_sorted
    render_edit_view
  end

  # ---------- Actions to Modify data: (create, update, destroy, etc.) ---------

  def create
    @glossary_term = build_new_glossary_term
    update_good_images
    # Set in memory before save so must_have_description_or_image's
    # thumb_image check can see it -- the has_many :through `images`
    # join can't be created until the term has an id, so that part
    # waits for attach_good_images, after save.
    assign_thumb_image_from_good_images
    return reload_form("new") unless @glossary_term.save

    attach_good_images
    redirect_to(glossary_term_path(@glossary_term.id))
  end

  def update
    return unless find_glossary_term!

    update_good_images
    detach_removed_images
    assign_glossary_term_attributes
    return reload_form("edit") unless @glossary_term.save

    attach_good_images
    redirect_to(glossary_term_path(@glossary_term.id))
  end

  def destroy
    return unless find_glossary_term!
    return if redirect_non_admins!

    old_images = @glossary_term.images.to_a
    # Refetch fresh (non-strict_loading) for the destroy cascade.
    if GlossaryTerm.find(@glossary_term.id).destroy
      handle_glossary_term_destroyed(old_images)
    else
      redirect_to(glossary_term_path(@glossary_term.id))
    end
  end

  def handle_glossary_term_destroyed(old_images)
    destroy_unused_images(old_images)
    flash_notice(
      :runtime_destroyed_id.t(type: :glossary_term, value: params[:id])
    )
    redirect_to(glossary_terms_path)
  end

  private

  # --------- show, create, edit private methods

  def build_new_glossary_term
    term = GlossaryTerm.new(
      user: @user,
      name: params[:glossary_term][:name],
      description: params[:glossary_term][:description]
    )
    term.current_user = @user
    term
  end

  # Doesn't use `find_or_goto_index` because we need the includes
  def find_glossary_term!
    @glossary_term = GlossaryTerm.show_includes.safe_find(params[:id]) ||
                     flash_error_and_goto_index(GlossaryTerm, params[:id])
  end

  def redirect_non_admins!
    return false if in_admin_mode?

    flash_warning(:permission_denied.t)
    redirect_to(glossary_term_path(@glossary_term.id))
    true
  end

  def destroy_unused_images(images)
    images.each do |image|
      image.destroy if image.reload&.all_subjects&.empty?
    end
  end

  def assign_glossary_term_attributes
    @glossary_term.attributes = params[:glossary_term].
                                permit(:name, :description)
    assign_thumb_image_id
    @glossary_term.locked = params[:glossary_term][:locked] if in_admin_mode?
    @glossary_term.current_user = @user
  end

  # Ignores a submitted id that isn't one of the term's attached
  # images, or among the images about to be attached by
  # `attach_good_images`, rather than raising -- the id arrives as a
  # plain radio value a client could tamper with.
  def assign_thumb_image_id
    thumb_id = params[:glossary_term].permit(:thumb_image_id)[:thumb_image_id]
    return if thumb_id.blank?
    return unless @glossary_term.images.exists?(id: thumb_id) ||
                  @good_images.any? { |image| image.id.to_s == thumb_id }

    @glossary_term.thumb_image_id = thumb_id
  end

  # Only on `create`, where there's no existing thumb_image_id field
  # to read a choice from yet (the carousel renders the thumb radio,
  # but the term has no id for `assign_thumb_image_id`'s
  # already-attached check to run against). Falls back to the first
  # uploaded image, matching GlossaryTerm#add_image's default.
  def assign_thumb_image_from_good_images
    return if @good_images.empty?

    thumb_id = params[:glossary_term].permit(:thumb_image_id)[:thumb_image_id]
    @glossary_term.thumb_image = @good_images.find do |image|
      image.id.to_s == thumb_id
    end || @good_images.first
  end

  # Images::GoodImagesUpdatable's hooks onto this record/params shape.
  # update_good_images/detach_removed_images come from there -- the
  # term's current images are pre-filled into good_images on edit (see
  # #edit above), so removing one in the carousel and saving detaches
  # it, the same as Observation's form.
  def good_images_target
    @glossary_term
  end

  def good_images_param_key
    :glossary_term
  end

  # Pushes onto `images` directly, not via `add_image` -- thumb
  # selection is already decided before save, and `add_image`'s
  # `thumb_image.nil?` check lazily reloads a strict-loaded association
  # once `thumb_image_id=` invalidates its cache.
  def attach_good_images
    @good_images.each do |image|
      next if @glossary_term.images.include?(image)

      @glossary_term.images << image
      image.current_user = @user
      image.log_create_for(@glossary_term)
    end
  end

  def reload_form(form)
    flash_object_errors(@glossary_term)
    case form
    when "new" then render_new_view_invalid
    when "edit" then render_edit_view_invalid
    end
  end

  def render_new_view(status: :ok, **render_opts)
    render(Views::Controllers::GlossaryTerms::New.new(
             glossary_term: @glossary_term,
             user: @user,
             good_images: @good_images || []
           ),
           status: status, **render_opts)
  end

  def render_edit_view(status: :ok, **render_opts)
    render(Views::Controllers::GlossaryTerms::Edit.new(
             glossary_term: @glossary_term,
             user: @user,
             good_images: @good_images || []
           ),
           status: status, **render_opts)
  end
end
