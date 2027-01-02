# frozen_string_literal: true

module Views::Controllers::Participants
  class Index
    # One Participant in the index: the name, then the account, the iNat
    # handle and the spellings recorded for them.
    class Item < Views::Base
      prop :participant, ::Participant

      def view_template
        h4(class: "mt-1") do
          Link(type: :get, name: @participant.name,
               target: participant_path(@participant.id))
        end
        render_identities
        render_spellings
      end

      private

      def render_identities
        return unless @participant.user || @participant.inat_handle

        div do
          render_account
          render_inat_handle
        end
      end

      def render_account
        return unless @participant.user

        span(class: "mr-3") do
          plain(append_colon(:participant_account.l))
          Link(type: :user, user: @participant.user)
        end
      end

      def render_inat_handle
        return unless (handle = @participant.inat_handle)

        span { plain(append_colon(:participant_inat_handle.l) + handle) }
      end

      def render_spellings
        spellings = @participant.spellings.map(&:spelling)
        return if spellings.empty?

        div(class: "participant-spellings") do
          plain(append_colon(:participant_spellings.l) + spellings.join(", "))
        end
      end
    end
  end
end
