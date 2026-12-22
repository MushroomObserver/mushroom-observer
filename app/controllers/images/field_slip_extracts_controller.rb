# frozen_string_literal: true

module Images
  # Machine-reads a field slip photo and lets the collector -- or a
  # reviewer -- check the result before any of it reaches the
  # observation (see FieldSlip::Extractor).
  #
  # Open to the image's owner (their photo, their record), to
  # admins of a project the image's observations belong to, and to
  # site admins (see `FieldSlipExtract.permitted?`) -- not to everyone,
  # since each call costs money and writes to a record. `create` always
  # re-reads -- extraction changes over time and a fresh read is the
  # point of pressing the button again.
  class FieldSlipExtractsController < ApplicationController
    before_action :login_required
    before_action :find_image!
    before_action :permission_required

    # Enqueues the read (see ExtractFieldSlipJob) and lands on the
    # review page, which shows its progress -- the ~15s provider call
    # used to run right here behind a spinnerless request. Also the
    # retry path when a read failed.
    def create
      ExtractFieldSlipJob.request(image: @image, user: @user)
      redirect_to(edit_image_field_slip_extract_path(
                    @image.id, **status_context.list_params
                  ))
    end

    # Three states: a completed extract renders the review form; a
    # pending or failed one renders the self-refreshing Status page;
    # no extract at all is only worth waiting on when the caller said
    # so (`await=1`, set by the observation-create redirect while the
    # QR jobs are still attaching the slip and starting the read).
    def edit
      @extract = FieldSlipExtract.find_by(image_id: @image.id)
      return render_status unless @extract&.complete?
      return unless extract_or_redirect!

      review_context.claim!
      render_edit_view
    end

    def update
      return unless extract_or_redirect!

      attach_ticked_code
      apply_chosen_fields
      reconcile_slip_project
      outcome = propose_name
      # An unrecognized or ambiguous name needs the reviewer to confirm
      # before a Name is created, so the page comes back with the
      # resolver's feedback. The field writes above already landed --
      # re-running them on the resubmit is a no-op, since the values are
      # then identical.
      return rerender_for_name_approval(outcome) if outcome.needs_approval?

      @extract.mark_reviewed!(@user)
      FieldSlipClaim.release(observation_id: @observation.id, user: @user)
      flash_extract_saved(outcome)
      redirect_after_save
    end

    private

    # No `layout:` option -- `Views::FullPageBase#around_template`
    # picks the wrapping layout itself (see ApplicationController).
    # `name_feedback:`/`given_name:` are set only on the confirmation
    # round-trip from `rerender_for_name_approval`; a fresh `edit`
    # GET leaves both nil.
    def render_edit_view(status: :ok, name_feedback: nil, given_name: nil,
                         **render_opts)
      render(Views::Controllers::Images::FieldSlipExtracts::Edit.new(
               extract: @extract, observation: @observation, user: @user,
               name_feedback: name_feedback, given_name: given_name,
               context: review_context
             ),
             status: status, **render_opts)
    end

    def review_context
      @review_context ||= FieldSlip::ReviewContext.for(
        user: @user, observation: @observation,
        project_id: safe_integer(params[:review]),
        page: safe_integer(params[:page])
      )
    end

    # Before a read completes there is no extract to name the
    # Observation, so the photo's one on the list stands in.
    def status_context
      @observation ||= listed_observation || @image.observations.first
      return review_context if @observation

      FieldSlip::ReviewContext.new(user: @user, observation: nil)
    end

    def listed_observation
      project_id = safe_integer(params[:review])
      listed = ProjectObservation.where(project_id:).select(:observation_id)
      @image.observations.where(id: listed).first
    end

    def redirect_after_save
      if params[:next].present? && review_context.from_list?
        redirect_to_next_read
      else
        redirect_to(permanent_observation_path(@observation.id))
      end
    end

    def redirect_to_next_read
      project = review_context.project
      read = Project::SlipReview.new(project).
             claim_next_read(user: @user, except_image_id: @image.id)
      return redirect_to(listed_read_path(read.image_id)) if read

      flash_notice(:field_slip_review_none_left.t)
      redirect_to(project_slip_reviews_path(project.id,
                                            page: review_context.page))
    end

    # The review page of `image_id`, still on the Slip Review list.
    def listed_read_path(image_id)
      edit_image_field_slip_extract_path(image_id,
                                         **review_context.list_params)
    end

    # No return value: a `before_action` halts the chain when it
    # redirects, so signalling with true/false would be decoration.
    # Runs after `find_image!` because the permission needs the image
    # (ownership and its observations' projects), not just the user.
    def permission_required
      return unless @image
      return if FieldSlipExtract.permitted?(image: @image, user: @user,
                                            site_admin: in_admin_mode?)

      flash_error(:permission_denied.t)
      redirect_to(image_path(@image.id))
    end

    def find_image!
      @image = Image.safe_find(params[:image_id])
      return @image if @image

      flash_error(:runtime_object_not_found.t(type: :image,
                                              id: params[:image_id]))
      redirect_to(images_path)
      nil
    end

    # A pending or failed extract shows its status; a missing one
    # renders the same page in its not-scanned-yet state, whose scan
    # button is how a zbar-missed slip photo gets read at all -- this
    # is where the no-slip-detected flash on observation create links.
    def render_status
      render(Views::Controllers::Images::FieldSlipExtracts::Status.new(
               image: @image, extract: @extract, user: @user,
               context: status_context
             ))
    end

    # The extract and the observation it would be written to. Both have
    # to exist: an image with no observation has nothing to review into.
    def extract_or_redirect!
      @extract = FieldSlipExtract.find_by(image_id: @image.id)
      @observation = @extract&.observation
      return @observation if @observation

      flash_error(:field_slip_extract_missing.t)
      redirect_to(image_path(@image.id))
      nil
    end

    # The extract's template names the fields, so the same review works
    # whichever layout the slip was printed on.
    def name_field
      @extract.template.name_field
    end

    # Only when the reviewer ticked it. Unticked means "the slip says
    # this, don't propose it" -- the box starts clear for a name MO
    # doesn't hold, so creating one is always a deliberate choice.
    def propose_name
      unless params.dig(:use, name_field) == "1"
        return FieldSlip::Extractor::NameProposer::Outcome.new(
          status: :none, naming: nil, feedback: {}
        )
      end

      FieldSlip::Extractor::NameProposer.new(
        observation: @observation, user: @user, vote: params[:vote],
        name_params: {
          given_name: params.dig(:value, name_field),
          approved_name: params[:approved_name],
          chosen_name: params.dig(:chosen_name, :name_id)
        }
      ).propose
    end

    # The join decision at slip-attach time ran against the
    # observation's PRE-review data -- the create form's default date
    # and leftover locality. The review applies the slip's real date
    # and locality: exactly the fields the decision used, so
    # re-evaluate in BOTH directions. An observation now satisfying
    # the constraints joins the slip's project (and a slip that went
    # spare re-claims it); one now violating them leaves, together
    # with the slip -- the slip and its observations are in the
    # project together or not at all (#4932 invariant 2).
    def reconcile_slip_project
      @observation.reload
      slip = @observation.field_slip
      project = slip&.event_project
      return unless project

      if project.violates_constraints?(@observation)
        leave_slip_project(slip, project)
      else
        rejoin_slip_project(slip, project)
      end
    end

    def rejoin_slip_project(slip, project)
      return unless project.member?(@observation.user)

      unless @observation.projects.include?(project)
        project.add_observation(@observation)
        flash_notice(:field_slip_extract_project_joined.t(
                       title: project.title
                     ))
      end
      slip.update!(project: project) unless slip.project
    end

    # A violation with siblings in the occurrence is a data conflict
    # only a person can resolve -- the slip is legitimately claimed by
    # another observation there -- so the saved values stay, and this
    # observation leaves the occurrence and the project. With no
    # siblings the slip simply goes spare along with its observation
    # (`Project#remove_observation` releases the slip; a never-joined
    # observation just needs the slip stripped directly).
    def leave_slip_project(slip, project)
      occurrence = @observation.occurrence
      if occurrence&.observations&.many?
        detach_from_occurrence(occurrence)
        key = :field_slip_extract_conflict
      else
        release_spare_slip(slip)
        key = :field_slip_project_constraint_violation
      end
      project.remove_observation(@observation)
      flash_warning(key.t(code: slip.code, title: project.title))
    end

    def release_spare_slip(slip)
      slip.reload.update!(project: nil) if slip.reload.project
    end

    # Primary is handed to a sibling first: the occurrence's
    # primary-must-belong validation would otherwise reject the update.
    def detach_from_occurrence(occurrence)
      if occurrence.primary_observation_id == @observation.id
        sibling = occurrence.observations.where.not(id: @observation.id).
                  first
        occurrence.update!(primary_observation_id: sibling.id)
      end
      @observation.update!(occurrence: nil)
      occurrence.reload
      occurrence.recompute_has_specimen!
      occurrence.recalculate_consensus!(@user)
    end

    def flash_extract_saved(outcome)
      flash_notice(:field_slip_extract_saved.t)
      return unless outcome.proposed?

      flash_notice(:field_slip_extract_name_proposed.t(
                     name: outcome.naming.name.text_name
                   ))
    end

    def rerender_for_name_approval(outcome)
      flash_warning(:field_slip_extract_name_needs_approval.t)
      render_edit_view_invalid(
        name_feedback: outcome.feedback,
        given_name: params.dig(:value, name_field).to_s
      )
    end

    def apply_chosen_fields
      FieldSlip::Extractor::Applier.new(
        observation: @observation, chosen: chosen_fields, user: @user,
        template: @extract.template, inat_code: params[:inat] == "1"
      ).apply
    end

    # A ticked code row attaches the slip -- the manual path for what
    # ExtractFieldSlipJob#attach_read_code couldn't decide on its own
    # (an in-use slip resolved by hand, a corrected misread). Runs
    # before the field writes so the observation joins its project
    # first and the project's aliases apply to them.
    def attach_ticked_code
      code_field = @extract.template.code_field
      return unless params.dig(:use, code_field) == "1"

      # Normalized once, so lookups, the attach, and the flash all
      # speak the same code. An observation that is already in an
      # occurrence is handled too -- Attacher merges the occurrences
      # when the slip is on a different one.
      code = params.dig(:value, code_field).to_s.strip.upcase
      return if code.blank?

      existed = FieldSlip.exists?(code: code)
      result = FieldSlip::Attacher.attach(observation: @observation,
                                          code: code, user: @user,
                                          join_in_use: true)
      flash_attach_result(code, result, existed)
    end

    # "Created", "attached", or "joined", honestly: the code may have
    # named a pre-existing spare slip, or one already in use -- joining
    # its occurrence is this form's resolution of that case.
    def flash_attach_result(code, result, existed)
      case result
      when :attached
        key = existed ? :field_slip_attached : :field_slip_created
        flash_notice(key.t(code: code))
        @observation.reload
      when :joined
        flash_notice(:field_slip_extract_joined.t(code: code))
        @observation.reload
      when :merged
        flash_notice(:field_slip_extract_merged.t(code: code))
        @observation.reload
      else
        flash_warning(:field_slip_extract_attach_failed.t(
                        code: code,
                        reason: :"field_slip_attach_reason_#{result}".l
                      ))
      end
    end

    # Only the ticked rows, keyed by slip field, holding whatever text
    # the reviewer left in the input.
    # Both hashes can be absent entirely -- Rails drops an empty one, so
    # a form submitted with nothing ticked arrives without `use` at all.
    def chosen_fields
      ticked = (params[:use]&.to_unsafe_h || {}).
               select { |_k, v| v == "1" }.keys - [name_field]
      values = params[:value]&.to_unsafe_h || {}
      ticked.index_with { |field| values[field] }
    end
  end
end
