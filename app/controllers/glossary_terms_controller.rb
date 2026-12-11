# frozen_string_literal: true

# create and edit Glossary terms
class GlossaryTermsController < ApplicationController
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

    set_image_upload_ivars
    render_edit_view
  end

  # ---------- Actions to Modify data: (create, update, destroy, etc.) ---------

  def create
    @glossary_term = GlossaryTerm.new(
      user: @user,
      name: params[:glossary_term][:name],
      description: params[:glossary_term][:description]
    )
    @glossary_term.current_user = @user
    return reload_form("new") unless @glossary_term.save

    flash_macro_recovery_notice
    redirect_to(glossary_term_path(@glossary_term.id))
  end

  def update
    return unless find_glossary_term!

    assign_glossary_term_attributes
    return reload_form("edit") unless @glossary_term.save

    flash_macro_recovery_notice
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

  # Applies only on `update` -- `thumb_image_id` has no field on the
  # `new`/`create` form (images can't be attached until the term is
  # saved, see GlossaryTerms::ImagesController), so there's nothing to
  # validate there. Ignores a submitted id that isn't one of the
  # term's attached images, rather than raising, since the id arrives
  # as a plain radio value a client could tamper with.
  def assign_thumb_image_id
    thumb_id = params[:glossary_term].permit(:thumb_image_id)[:thumb_image_id]
    return if thumb_id.blank?
    return unless @glossary_term.images.exists?(id: thumb_id)

    @glossary_term.thumb_image_id = thumb_id
  end

  def flash_macro_recovery_notice
    return if @glossary_term.recovered_image_ids.blank?

    flash_notice(:glossary_term_images_macro_recovered.t)
  end

  def reload_form(form)
    flash_object_errors(@glossary_term)
    case form
    when "new" then render_new_view_invalid
    when "edit"
      set_image_upload_ivars
      render_edit_view_invalid
    end
  end

  # Defaults for the gallery's copyright_holder/license/year fields --
  # pre-filled from the current user, editable per upload.
  def set_image_upload_ivars
    @licenses = License.available_names_and_ids(@user.license)
    @upload_copyright_holder = @user.legal_name
    @upload_copyright_year = Time.zone.now.year
    @upload_license_id = @user.license&.id
  end

  def render_new_view(status: :ok, **render_opts)
    render(Views::Controllers::GlossaryTerms::New.new(
             glossary_term: @glossary_term
           ),
           status: status, **render_opts)
  end

  def render_edit_view(status: :ok, **render_opts)
    render(Views::Controllers::GlossaryTerms::Edit.new(
             glossary_term: @glossary_term,
             licenses: @licenses,
             upload_copyright_holder: @upload_copyright_holder,
             upload_copyright_year: @upload_copyright_year,
             upload_license_id: @upload_license_id
           ),
           status: status, **render_opts)
  end
end
