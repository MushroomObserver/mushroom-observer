# frozen_string_literal: true

# A Project's collector strings waiting to be confirmed, one cluster at
# a time: add the checked strings to the suggested Participant or a new
# one, and keep the unchecked ones apart from it.
module Projects
  class CollectorReviewsController < ApplicationController
    include ParticipantAdmin

    def show
      review = Project::CollectorReview.new(@project)
      position = review.position(position_param)
      group = review.groups[position]
      render(Views::Controllers::Projects::CollectorReviews::Show.new(
               project: @project, group:, position:, total: review.size,
               entries: group ? review.entries(group) : []
             ))
    end

    def create
      form = attach_params
      texts = Array(form[:texts]).compact_blank
      participant = attach_target(form)
      return redirect_with_error(:participant_attach_nothing) if texts.empty?
      return redirect_with_error(:participant_attach_no_one) unless participant

      attach(texts, participant)
      keep_apart(Array(form[:all]).compact_blank - texts, participant)
      redirect_to_review
    end

    def split
      form = params.fetch(:split_text, {}).permit(:text, :names)
      names = form[:names].to_s.split(/[\n;]/).map(&:squish).compact_blank
      return redirect_with_error(:participant_split_names_needed) if
        form[:text].blank? || names.size < 2

      split_text(form[:text], names)
    end

    private

    def attach_params
      params.fetch(:attach, {}).permit(:candidate, :name, :new,
                                       texts: [], all: [])
    end

    def attach_target(form)
      return Project::ParticipantConfirmation.named(form[:name]) if
        form[:new].present?

      Project::ParticipantConfirmation.candidate(form[:candidate])
    end

    def attach(texts, participant)
      confirmation = Project::ParticipantConfirmation.new(@project)
      confirmation.attach!(texts, participant)
      flash_confirmed(confirmation, participant.name)
    end

    def keep_apart(texts, participant)
      texts.each do |text|
        ParticipantDistinction.mark!(text, participant.name, user: @user)
      end
      flash_kept_apart(texts, participant.name)
    end

    def split_text(text, names)
      participants = names.map { |n| Project::ParticipantConfirmation.named(n) }
      confirmation = Project::ParticipantConfirmation.new(@project)
      confirmation.split!(text, participants)
      flash_confirmed(confirmation, participants.map(&:name).join(", "))
      redirect_to_review
    end

    # Says where each unchecked string went, so none seems lost.
    def flash_kept_apart(texts, name)
      return if texts.empty?

      review = Project::CollectorReview.new(@project)
      places = texts.map do |text|
        page = review.page_of(text)
        text = ERB::Util.html_escape(text)
        page ? :collector_review_page.l(text:, page:) : text
      end
      flash_notice(:collector_review_kept_apart.l(
                     name: ERB::Util.html_escape(name), texts: places.join(", ")
                   ))
    end

    def flash_confirmed(confirmation, name)
      flash_notice(:participant_attached.t(name: name,
                                           count: confirmation.changed))
      return if confirmation.skipped.empty?

      flash_warning(:participant_spellings_kept.t(
                      texts: confirmation.skipped.join(", ")
                    ))
    end

    def redirect_with_error(tag)
      flash_error(tag.t)
      redirect_to_review
    end

    # The next cluster takes the place of the one just settled.
    def redirect_to_review
      redirect_to(project_collector_review_path(project_id: @project.id,
                                                n: position_param))
    end
  end
end
