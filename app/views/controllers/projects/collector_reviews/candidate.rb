# frozen_string_literal: true

module Views::Controllers::Projects::CollectorReviews
  # Who a cluster's strings seem to name: their account with its login,
  # their Participant page and iNat username, and why they were
  # suggested.
  class Candidate < Views::Base
    prop :group, ::Project::ParticipantSuggestions::Group

    def view_template
      row = @group.candidate
      p(id: "collector_review_candidate") do
        next plain(:collector_review_no_candidate.l) unless row

        b { trusted_html(append_colon(:collector_review_suggested.l)) }
        render_identity(row)
      end
    end

    private

    def render_identity(row)
      if row.account
        Link(type: :get, name: row.account.unique_text_name,
             target: user_path(row.account.id))
      else
        plain(row.participant.name)
      end
      render_reason
      render_participant(row.participant)
      render_handle(row.inat_handle)
    end

    def render_reason
      whitespace
      plain(:collector_review_reason.l(
              reason: :"participant_reason_#{@group.reason}".l
            ))
    end

    def render_participant(participant)
      return unless participant

      separator
      Link(type: :get, name: :collector_review_participant_page.l,
           target: participant_path(participant.id))
    end

    def render_handle(handle)
      return if handle.blank?

      separator
      plain(:collector_review_inat.l(handle:))
    end

    def separator
      whitespace
      plain("|")
      whitespace
    end
  end
end
