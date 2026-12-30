# frozen_string_literal: true

# A Project's collector strings waiting to be confirmed as someone,
# grouped into clusters to review one at a time. For each string in a
# cluster: the Observations showing it and the slip images read for
# them, so a reviewer can look before deciding.
class Project::CollectorReview
  Entry = Data.define(:text, :observation_ids, :slip_image_ids) do
    def several_people?
      text.match?(Project::ParticipantSuggestions::SEVERAL_PEOPLE)
    end
  end

  def initialize(project)
    @project = project
  end

  def groups
    @groups ||= Project::ParticipantSuggestions.new(
      Project::ParticipantRoster.new(@project)
    ).groups
  end

  delegate :size, to: :groups

  # The cluster at a position, clamped to the ones there are.
  def position(index)
    index.to_i.clamp(0, [size - 1, 0].max)
  end

  def entries(group)
    texts = group.texts.map(&:first)
    obs = observation_ids(texts)
    slips = slip_images(obs.values.flatten)
    texts.map do |text|
      ids = obs[fold(text)] || []
      Entry.new(text:, observation_ids: ids,
                slip_image_ids: ids.flat_map { |id| slips[id] || [] }.uniq)
    end
  end

  private

  def observation_ids(texts)
    @project.observations.where(collector: texts).
      where.not(id: ObservationParticipant.collected.select(:observation_id)).
      order(:id).pluck(:collector, :id).
      group_by { |text, _id| fold(text) }.
      transform_values { |rows| rows.map(&:last) }
  end

  # The database compares collector text ignoring case and accents.
  def fold(text) = I18n.transliterate(text).downcase

  # Observation id => the ids of its images that have a slip read.
  def slip_images(obs_ids)
    ObservationImage.where(observation_id: obs_ids).
      where(image_id: FieldSlipExtract.select(:image_id)).
      order(:image_id).pluck(:observation_id, :image_id).
      group_by(&:first).transform_values { |rows| rows.map(&:last) }
  end
end
