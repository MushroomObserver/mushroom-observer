# frozen_string_literal: true

require("test_helper")

class NameObservationTest < UnitTestCase
  def test_where_proposed
    name = names(:lactarius_alpigenes)
    assert(name.deprecated?, "Test needs deprecated Name")
    assert_blank(Naming.where(name: name),
                 "Test needs name without Namings")
    assert_blank(Observation.where(name: name),
                 "Test needs name without Observations")
    approved_name = name.approved_name
    # Test must have an Obs of a synonym
    obs = Observation.create(name: approved_name, user: rolf)
    # and synonym must be proposed
    Naming.create(observation: obs, name: obs.name, user: obs.user)

    obss = Name::Observations.new(name)

    assert_blank(
      obss.where_name_proposed,
      "`where_name_proposed` should be blank if only a synonym was proposed"
    )
    assert_blank(
      obss.where_taxon_proposed,
      "`where_taxon_proposed` should be blank " \
      "unless the Name was proposed for another taxon"
    )
  end

  def test_each_variant_counts_its_observations
    name = names(:lactarius_alpigenes)
    synonym = name.approved_name
    of_name = observed_as(name, proposed: name)
    of_synonym = observed_as(synonym, proposed: synonym)
    of_other = observed_as(names(:agaricus_campestris), proposed: name)

    obss = Name::Observations.new(name)

    assert_equal([of_name.id], obss.of_taxon_this_name.ids)
    assert_equal([of_synonym.id], obss.of_taxon_other_names.ids)
    assert_equal([of_name.id, of_synonym.id].sort,
                 obss.of_taxon_any_name.ids.sort)
    assert_equal([of_other.id], obss.where_taxon_proposed.ids)
    assert_equal([of_name.id, of_other.id].sort,
                 obss.where_name_proposed.ids.sort)
    assert_equal(1, obss.of_taxon_this_name.size)
  end

  def test_best_images_are_the_six_highest_voted_thumbnails
    name = names(:lactarius_alpigenes)
    images = Image.order(:id).first(7)
    obss = images.each_with_index.map do |image, votes|
      obs = observed_as(name, proposed: name)
      obs.update_columns(thumb_image_id: image.id, vote_cache: votes)
      obs
    end
    observed_as(name, proposed: name) # no thumbnail, so left out

    found = Name::Observations.new(name)

    assert_equal(obss.reverse.map(&:id), found.has_images.ids)
    assert_equal(images.last(6).map(&:id).sort,
                 found.best_images.map(&:id).sort)
  end

  private

  def observed_as(name, proposed:)
    obs = Observation.create!(name: name, user: rolf)
    Naming.create!(observation: obs, name: proposed, user: rolf)
    obs
  end
end
