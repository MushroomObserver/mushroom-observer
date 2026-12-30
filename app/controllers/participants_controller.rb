# frozen_string_literal: true

# Index, show, create, edit and (for site admins) delete Participants.
# Any logged-in User may create or edit one; hiding is in
# Participants::VisibilityController.
class ParticipantsController < ApplicationController
  before_action :login_required, except: [:index, :show]
  before_action :store_location, except: [:create, :update, :destroy]

  def index
    params[:hidden] = "false" unless params[:hidden].to_s == "true"
    build_index_with_query
  end

  def show
    return unless find_participant!

    versions = ParticipantVersion.where(participant: @participant).
               newest_first.to_a
    render(Views::Controllers::Participants::Show.new(
             participant: @participant, role_counts:, versions:,
             log_users: log_users(versions), user: @user
           ))
  end

  def new
    @participant = Participant.new
    render_new_view
  end

  def edit
    return unless find_participant!

    render_edit_view
  end

  def create
    @participant = Participant.new
    return render_new_view_invalid unless save_participant

    flash_notice(:runtime_created_id.t(type: :participant,
                                       value: @participant.id))
    redirect_to(participant_path(@participant.id))
  end

  def update
    return unless find_participant!
    return render_edit_view_invalid unless save_participant

    flash_notice(:runtime_updated_id.t(type: :participant,
                                       value: @participant.id))
    redirect_to(participant_path(@participant.id))
  end

  def destroy
    return unless find_participant!
    return redirect_non_admins! unless in_admin_mode?

    Participant.find(@participant.id).destroy!
    flash_notice(:runtime_destroyed_id.t(type: :participant,
                                         value: params[:id]))
    redirect_to(participants_path)
  end

  private

  def find_participant!
    @participant = Participant.show_includes.safe_find(params[:id]) ||
                   flash_error_and_goto_index(Participant, params[:id])
  end

  def role_counts
    ObservationParticipant.where(participant: @participant).
      group(:role).count
  end

  def log_users(versions)
    User.where(id: versions.map { |v| v.whodunnit.to_i }).index_by(&:id)
  end

  def redirect_non_admins!
    flash_warning(:permission_denied.t)
    redirect_to(participant_path(@participant.id))
  end

  def save_participant
    saved = Participant::Editor.new(@participant).save(participant_params)
    flash_object_errors(@participant) unless saved
    saved
  end

  def participant_params
    params.fetch(:participant, {}).
      permit(:name, :inat_username, :user_login, :spellings)
  end

  def render_index_view
    render(Views::Controllers::Participants::Index.new(
             query: @query, pagination_data: @pagination_data,
             objects: @objects, hidden: params[:hidden].to_s == "true"
           ))
  end

  def index_display_opts(opts, _query)
    { letters: true, num_per_page: 50,
      include: [:user, :spellings] }.merge(opts)
  end

  def render_new_view(status: :ok, **render_opts)
    render(Views::Controllers::Participants::New.new(
             participant: @participant
           ), status: status, **render_opts)
  end

  def render_edit_view(status: :ok, **render_opts)
    render(Views::Controllers::Participants::Edit.new(
             participant: @participant
           ), status: status, **render_opts)
  end
end
