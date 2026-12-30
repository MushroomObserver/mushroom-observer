# frozen_string_literal: true

module Views::Controllers::Participants
  # A Participant's page: who they are (account, iNat handle,
  # spellings), how many Observations name them in each role, and the
  # change log.
  class Show < Views::FullPageBase
    prop :participant, ::Participant
    prop :role_counts, _Hash(String, Integer)
    prop :versions, _Array(::ParticipantVersion)
    prop :log_users, _Hash(Integer, ::User), default: -> { {} }
    prop :user, _Nilable(::User)

    def view_template
      add_show_title(@participant)
      add_context_nav(::Tab::Participant::ShowNav.new(
                        participant: @participant, user: @user,
                        admin: in_admin_mode?
                      ))
      container_class(:text)

      render_status
      render_details
      render(ChangeLog.new(versions: @versions, users: @log_users))
    end

    private

    def render_status
      if (survivor = @participant.merged_into)
        Alert(level: :info, class: "mb-3") do
          plain(append_colon(:participant_merged_into.l))
          Link(type: :get, name: survivor.name,
               target: participant_path(survivor.id))
        end
      elsif @participant.hidden
        Alert(level: :warning, message: :participant_is_hidden.l,
              class: "mb-3")
      end
    end

    def render_details
      Panel(id: "participant_details") do |panel|
        panel.with_body do
          render_account
          render_inat_handle
          render_spellings
          render_observation_counts
        end
      end
    end

    def render_account
      return unless @participant.user

      div do
        plain(append_colon(:participant_account.l))
        Link(type: :user, user: @participant.user)
      end
    end

    def render_inat_handle
      return unless (handle = @participant.inat_handle)

      div do
        plain(append_colon(:participant_inat_handle.l))
        Link(type: :get, name: handle, new_tab: true,
             target: "https://www.inaturalist.org/people/#{handle}")
      end
    end

    def render_spellings
      spellings = @participant.spellings.map(&:spelling)
      return if spellings.empty?

      div(id: "participant_spellings") do
        plain(append_colon(:participant_spellings.l) + spellings.join(", "))
      end
    end

    def render_observation_counts
      div(id: "participant_observations", class: "mt-2") do
        ObservationParticipant.roles.each_key do |role|
          count = @role_counts[role].to_i
          next if count.zero?

          div { render_role_link(role, count) }
        end
      end
    end

    def render_role_link(role, count)
      Link(type: :get,
           name: :"participant_role_#{role}_count".l(count: count),
           target: observations_path(participant: @participant.id))
    end
  end
end
