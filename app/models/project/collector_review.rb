# frozen_string_literal: true

# A Project's collector strings waiting to be confirmed as someone,
# grouped into clusters to review one at a time. For each string in a
# cluster: the Observations showing it and the slip images read for
# them, so a reviewer can look before deciding.
class Project::CollectorReview
  # A slip read: the image read, and the code of the slip, or nil
  # when the Observation has no Field Slip. One per slip, though
  # several photos of a slip may each have been read.
  Slip = Data.define(:image_id, :observation_id, :code)

  Entry = Data.define(:text, :observation_ids, :slips)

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

  # The page, counted from 1, of the group holding the text.
  def page_of(text)
    index = groups.index { |group| group.texts.any? { |t, _| t == text } }
    index && index + 1
  end

  def entries(group)
    texts = group.texts.map(&:first)
    obs = observation_ids(texts)
    slips = slips_by_observation(obs.values.flatten)
    texts.map do |text|
      ids = obs[fold(text)] || []
      Entry.new(text:, observation_ids: ids, slips: slips_for(ids, slips))
    end
  end

  private

  def slips_for(obs_ids, slips)
    obs_ids.flat_map { |id| slips[id] || [] }.
      uniq { |slip| slip.code || slip.observation_id }
  end

  def observation_ids(texts)
    @project.observations.where(collector: texts).
      where.not(id: ObservationParticipant.collected.select(:observation_id)).
      order(:id).pluck(:collector, :id).
      group_by { |text, _id| fold(text) }.
      transform_values { |rows| rows.map(&:last) }
  end

  # The database compares collector text ignoring case and accents.
  def fold(text) = I18n.transliterate(text).downcase

  # Observation id => its images that have a slip read.
  def slips_by_observation(obs_ids)
    codes = slip_codes(obs_ids)
    ObservationImage.where(observation_id: obs_ids).
      where(image_id: FieldSlipExtract.select(:image_id)).
      order(:image_id).pluck(:observation_id, :image_id).
      map { |obs_id, image_id| Slip.new(image_id, obs_id, codes[obs_id]) }.
      group_by(&:observation_id)
  end

  def slip_codes(obs_ids)
    Observation.where(id: obs_ids).joins(occurrence: :field_slip).
      pluck(:id, FieldSlip[:code]).to_h
  end
end
