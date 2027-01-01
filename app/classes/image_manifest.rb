# frozen_string_literal: true

require("csv")

# Nightly manifest of exportable Images for bulk download, one row per
# (Image, Observation) pair. Written by script/image_manifest.rb from
# script/update_snapshots; public/fetch_mo_images.py reads it.
class ImageManifest
  HEADERS = %w[
    image_id observation_id group_id name_id name rank
    obs_vote_cache image_vote_cache license copyright_holder width height
  ].freeze

  BATCH_SIZE = 2_000

  # Writes to a sibling temp file and renames it into place, so a
  # download mid-run gets the previous manifest, not a partial one.
  def write_file(path)
    tmp = "#{path}.tmp"
    File.open(tmp, "w") { |io| write(io) }
    File.rename(tmp, path)
  end

  def write(io)
    io << CSV.generate_line(HEADERS)
    Observation.in_batches(of: BATCH_SIZE) do |batch|
      rows_for(batch.pluck(:id, :name_id, :vote_cache)).each do |row|
        io << CSV.generate_line(row)
      end
    end
  end

  private

  def rows_for(observations)
    obs_by_id = observations.index_by(&:first)
    pairs = ObservationImage.where(observation_id: obs_by_id.keys).
            order(:observation_id, :image_id).
            pluck(:image_id, :observation_id)
    images = image_data(pairs.map(&:first).uniq)
    pairs.filter_map do |image_id, obs_id|
      row(images[image_id], obs_by_id[obs_id])
    end
  end

  def row(image, observation)
    return unless image

    obs_id, name_id, obs_vote = observation
    name = resolved_name(name_id)
    return unless name

    image_id, image_vote, license_id, holder, width, height = image
    license = licenses[license_id]
    return unless license

    [image_id, obs_id, group_ids.fetch(obs_id, obs_id), *name,
     obs_vote, image_vote, license, holder, width, height]
  end

  def image_data(ids)
    Image.where(id: ids, ok_for_export: true).
      pluck(:id, :vote_cache, :license_id, :copyright_holder,
            :width, :height).
      index_by(&:first)
  end

  # [name_id, text_name, rank] of the name to report: the Name itself,
  # or for a deprecated one its best preferred synonym. nil for a
  # deprecated Name with no accepted synonym.
  def resolved_name(name_id)
    @resolved_names ||= {}
    return @resolved_names[name_id] if @resolved_names.key?(name_id)

    @resolved_names[name_id] = resolve(name_id)
  end

  def resolve(name_id)
    id, text_name, rank, deprecated = names[name_id]
    return [id, text_name, rank] if id && !deprecated

    best = Name.find_by(id: name_id)&.best_preferred_synonym
    best && [best.id, best.text_name, best.rank]
  end

  def names
    @names ||= Name.pluck(:id, :text_name, :rank, :deprecated).
               index_by(&:first)
  end

  # observation_id => lowest observation_id among the Observations
  # connected to it through shared Images. An Observation sharing no
  # Image is absent and forms a group of one.
  def group_ids
    @group_ids ||= ObservationGroups.new(shared_image_pairs).to_h
  end

  def shared_image_pairs
    shared = ObservationImage.group(:image_id).
             having(ObservationImage[:id].count.gt(1)).
             select(:image_id)
    ObservationImage.where(image_id: shared).
      pluck(:image_id, :observation_id)
  end

  def licenses
    @licenses ||= License.pluck(:id, :url, :display_name).
                  to_h { |id, url, name| [id, short_license(url, name)] }
  end

  # "https://creativecommons.org/licenses/by-nc-sa/3.0/" => "CC-BY-NC-SA 3.0"
  def short_license(url, display_name)
    case url.to_s
    when %r{/public-?domain/(zero|cc0)/}
      "CC0"
    when %r{/licenses/([a-z-]+)/([\d.]+)}
      "CC-#{Regexp.last_match(1).upcase} #{Regexp.last_match(2)}"
    else
      display_name
    end
  end

  # Union-find over (image_id, observation_id) pairs.
  class ObservationGroups
    def initialize(pairs)
      @parent = {}
      pairs.group_by(&:first).each_value do |image_pairs|
        obs_ids = image_pairs.map(&:last)
        obs_ids.each { |obs_id| union(obs_ids.first, obs_id) }
      end
    end

    def to_h
      members = @parent.keys.group_by { |obs_id| find(obs_id) }
      members.each_value.with_object({}) do |obs_ids, groups|
        lowest = obs_ids.min
        obs_ids.each { |obs_id| groups[obs_id] = lowest }
      end
    end

    private

    def find(obs_id)
      @parent[obs_id] ||= obs_id
      @parent[obs_id] = find(@parent[obs_id]) if @parent[obs_id] != obs_id
      @parent[obs_id]
    end

    def union(one, two)
      root_one = find(one)
      root_two = find(two)
      @parent[root_two] = root_one unless root_one == root_two
    end
  end
end
