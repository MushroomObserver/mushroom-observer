# frozen_string_literal: true

# Visible Participants whose name, or a spelling of it, has a word
# starting with the letter typed. Each shows the text it writes as a
# collector: the User's name and login when there is an account.
# Given params[:project_id], the Participants on that Project's
# Observations come first. Verified Users with no Participant yet follow,
# with no id: their text names the User, and saving it creates the
# User's Participant.
class Autocomplete::ForParticipant < Autocomplete::ByString
  def initialize(params = {})
    super
    @project_id = params[:project_id].to_i
  end

  def rough_matches(letter)
    matches_array(Participant.visible.where(merged_into_id: nil).
                  where(id: starting_with(letter)).includes(:user).to_a) +
      users_without_participant(letter)
  end

  def exact_match(string)
    participant = Participant.matching(string)
    return [] unless participant && !participant.hidden

    matches_array([participant])
  end

  private

  def starting_with(letter)
    named = Participant.where(word_start(Participant[:name], letter))
    spelled = ParticipantSpelling.
              where(word_start(ParticipantSpelling[:spelling], letter)).
              select(:participant_id)
    named.or(Participant.where(id: spelled)).select(:id)
  end

  def users_without_participant(letter)
    User.verified.where.not(id: Participant.where.not(user_id: nil).
                                select(:user_id)).
      where(word_start(User[:login], letter).
            or(word_start(User[:name], letter))).
      order(:name, :login).map { |user| { name: user.unique_text_name, id: 0 } }
  end

  def word_start(column, letter)
    column.matches("#{letter}%").or(column.matches("% #{letter}%"))
  end

  def matches_array(participants)
    on_project = project_participant_ids
    participants.map { |p| { name: p.collector_text, id: p.id } }.
      sort_by { |m| [on_project.include?(m[:id]) ? 0 : 1, m[:name]] }
  end

  def project_participant_ids
    return Set.new if @project_id.zero?

    ObservationParticipant.
      where(observation_id: ProjectObservation.where(project_id: @project_id).
                            select(:observation_id)).
      distinct.pluck(:participant_id).to_set
  end
end
