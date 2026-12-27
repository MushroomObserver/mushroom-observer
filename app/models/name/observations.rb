# frozen_string_literal: true

class Name
  # The Name page's "Observations of ..." variants. Each is a relation
  # over the Observations where the Name or a synonym was proposed, so
  # `.size` is a COUNT in the database. A Name like Fungi has tens of
  # thousands of these, too many to load and count in Ruby.
  class Observations
    attr_reader :all, :name, :name_ids, :other_name_ids

    def initialize(name)
      @name = name
      @name_ids = name.synonym_ids
      @other_name_ids = name.other_synonym_ids
      @all = proposed(@name_ids)
    end

    # "Observations of this name"
    def of_taxon_this_name
      @all.where(name_id: @name.id)
    end

    # "Observations of this taxon, other names"
    def of_taxon_other_names
      @all.where(name_id: @other_name_ids)
    end

    # "Observations of this taxon, any name"
    def of_taxon_any_name
      @all.where(name_id: @name_ids)
    end

    # "Observations of other taxa, this taxon proposed"
    def where_taxon_proposed
      @all.where.not(name_id: @name_ids)
    end

    # "Observations of any taxon, this name proposed"
    def where_name_proposed
      proposed(@name.id)
    end

    def has_images # rubocop:disable Naming/PredicatePrefix
      of_taxon_this_name.where.not(thumb_image_id: nil).
        order(vote_cache: :desc, id: :desc)
    end

    def best_images
      image_ids = has_images.limit(6).pluck(:thumb_image_id)
      # One new lookup for the images. Order these by image votes
      Image.interactive_includes.where(id: image_ids).order(vote_cache: :desc)
    end

    private

    def proposed(name_ids)
      Observation.where(
        id: Naming.where(name_id: name_ids).select(:observation_id)
      )
    end
  end
end
