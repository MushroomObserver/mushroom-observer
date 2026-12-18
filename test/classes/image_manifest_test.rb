# frozen_string_literal: true

require("test_helper")

class ImageManifestTest < UnitTestCase
  def setup
    super
    @obs = observations(:detailed_unknown_obs)
    @image = images(:in_situ_image)
  end

  def test_header
    assert_equal(ImageManifest::HEADERS, manifest_rows.first.headers)
  end

  def test_row_for_an_image_on_an_observation
    row = row_for(@image, @obs)

    assert_equal(
      { "group_id" => @obs.id.to_s, "name_id" => @obs.name_id.to_s,
        "name" => @obs.name.text_name, "rank" => @obs.name.rank,
        "license" => "CC-BY-NC-SA 3.0",
        "copyright_holder" => @image.copyright_holder,
        "width" => @image.width.to_s, "height" => @image.height.to_s },
      row.to_h.slice("group_id", "name_id", "name", "rank", "license",
                     "copyright_holder", "width", "height")
    )
  end

  def test_skips_images_not_ok_for_export
    @image.update!(ok_for_export: false)

    assert_nil(row_for(@image, @obs))
  end

  def test_skips_images_with_no_license
    @image.update_column(:license_id, 0)

    assert_nil(row_for(@image, @obs))
  end

  def test_deprecated_name_reports_its_preferred_synonym
    @obs.update!(name: names(:petigera))
    row = row_for(@image, @obs)

    assert_equal(names(:peltigera).id.to_s, row["name_id"])
    assert_equal("Peltigera", row["name"])
  end

  def test_drops_deprecated_name_with_no_accepted_synonym
    name = names(:petigera)
    name.update!(synonym_id: nil)
    @obs.update!(name: name)

    assert_nil(row_for(@image, @obs))
  end

  def test_shared_image_gets_a_row_per_observation_in_one_group
    other = observations(:coprinus_comatus_obs)
    other.images << @image
    rows = [row_for(@image, @obs), row_for(@image, other)]
    lowest = [@obs.id, other.id].min.to_s

    assert_equal([lowest, lowest], rows.pluck("group_id"))
  end

  def test_groups_chain_through_shared_images
    groups = ImageManifest::ObservationGroups.new(
      [[1, 30], [1, 20], [2, 20], [2, 10], [3, 40], [3, 50]]
    ).to_h

    assert_equal({ 10 => 10, 20 => 10, 30 => 10, 40 => 40, 50 => 40 },
                 groups)
  end

  def test_short_license_forms
    manifest = ImageManifest.new

    assert_equal(
      ["CC-BY-SA 3.0", "CC0", "CC0", "Other"],
      [["https://creativecommons.org/licenses/by-sa/3.0/", "x"],
       ["https://creativecommons.org/publicdomain/zero/1.0/", "x"],
       ["https://creativecommons.org/public-domain/cc0/", "x"],
       ["https://example.com/", "Other"]].
        map { |url, name| manifest.send(:short_license, url, name) }
    )
  end

  # A fresh checkout has no tmp/ until some other test makes one, so
  # writing there depends on test order.
  def test_write_file_replaces_the_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, "image_manifest.csv")
      File.write(path, "stale")
      ImageManifest.new.write_file(path)

      assert_equal(ImageManifest::HEADERS.join(","),
                   File.foreach(path).first.chomp)
      assert_not(File.exist?("#{path}.tmp"))
    end
  end

  private

  def manifest_rows
    io = StringIO.new
    ImageManifest.new.write(io)
    CSV.parse(io.string, headers: true)
  end

  def row_for(image, obs)
    manifest_rows.find do |row|
      row["image_id"] == image.id.to_s &&
        row["observation_id"] == obs.id.to_s
    end
  end
end
