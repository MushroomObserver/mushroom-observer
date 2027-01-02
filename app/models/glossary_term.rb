# frozen_string_literal: true

# Glossary of mycological terms, with illustrations.
#
# NOTE: Glossary terms are attached to one or more images via the glue table
# glossary_term_images.  This table includes the thumbnail!!!!
class GlossaryTerm < AbstractModel
  require("acts_as_versioned")
  include VersionedByCurrentUser

  belongs_to(:thumb_image,
             class_name: "Image",
             inverse_of: :thumb_glossary_terms)
  belongs_to :user
  belongs_to :rss_log

  has_many :glossary_term_images, dependent: :destroy
  has_many :images, through: :glossary_term_images

  validates :name, presence: {
    message: proc { :glossary_error_name_blank.t }
  }
  # rubocop:disable Rails/UniqueValidationWithoutIndex
  # It's not worth indexing :name in the db;
  # Uniqueness of this attribute is nice, but not critical
  validates :name, uniqueness: {
    case_sensitive: false,
    message: proc { :glossary_error_duplicate_name.t }
  }
  # rubocop:enable Rails/UniqueValidationWithoutIndex
  validate :must_have_description_or_image

  ALL_TERM_FIELDS = [:name, :description].freeze
  acts_as_versioned(
    if_changed: ALL_TERM_FIELDS,
    association_options: { dependent: :nullify }
  )
  non_versioned_columns.push(
    "thumb_image_id",
    "created_at",
    "updated_at",
    "rss_log_id",
    "locked"
  )
  scope :order_by_default,
        -> { order_by(::Query::GlossaryTerms.default_order) }

  scope :name_has,
        ->(str) { search_columns(GlossaryTerm[:name], str) }
  scope :description_has,
        ->(str) { search_columns(GlossaryTerm[:description], str) }

  scope :pattern, lambda { |phrase|
    exact_match_or(phrase) do
      cols = (GlossaryTerm[:name] + GlossaryTerm[:description].coalesce(""))
      search_columns(cols, phrase).distinct
    end
  }

  scope :show_includes, lambda {
    strict_loading.includes(
      # `glossary_term_images: :image` preloads the polymorphic image
      # so `glossary_term.remove_image(image)` cascade doesn't lazy-load.
      { glossary_term_images: :image },
      { images: [:copyright_changes,
                 :glossary_terms,
                 :image_votes,
                 :license,
                 :observations,
                 :profile_users,
                 :project_images,
                 :thumb_glossary_terms,
                 :thumb_observations,
                 :visual_group_images] },
      { thumb_image: :image_votes },
      :rss_log,
      :user,
      { versions: :user }
    )
  }

  # Automatically log standard events.
  self.autolog_events = [:created!, :updated!, :destroyed!]

  def text_name
    name
  end

  def format_name(_user = nil)
    name
  end

  def unique_format_name(_user = nil)
    unique_text_name
  end

  def unique_text_name
    "#{name} (#{id})"
  end

  def can_edit?(_user)
    true
  end

  def add_image(image)
    return false unless image
    return false if images.include?(image)

    self.thumb_image = image if thumb_image.nil?
    images.push(image)
  end

  # `images.delete` is a has_many :through -- it removes the join row
  # immediately, not on save. Wrapped in a transaction with the thumb
  # reassignment so a failed save (e.g. must_have_description_or_image,
  # removing the last image from a description-less term) rolls the
  # detach back too, instead of leaving thumb_image_id pointing at an
  # image no longer in `images`.
  def remove_image(image)
    return true unless images.member?(image)

    success = true
    GlossaryTerm.transaction do
      images.delete(image)
      next unless thumb_image == image

      self.thumb_image = images.first
      success = save
      raise(ActiveRecord::Rollback) unless success
    end
    success
  end

  def other_images
    images.where.not(id: thumb_image_id)
  end

  # List of attached images, thumbnail first, the rest in #show's
  # other_images order (vote_cache descending) -- feeds the edit
  # form's good_image_ids with the term's current images alongside
  # any pending uploads. Sorts the already-loaded `images` in memory,
  # not `other_images.order(...)` -- that scoped query would issue a
  # fresh, non-eager-loaded fetch, losing show_includes' preloaded
  # :license and tripping strict_loading in the edit form.
  def images_sorted
    images.sort_by do |img|
      [img.id == thumb_image_id ? 0 : 1, -(img.vote_cache || 0)]
    end
  end

  ##############################################################################

  private

  def must_have_description_or_image
    return if description.present? || thumb_image.present?

    errors.add(:base, :glossary_error_description_or_image)
  end
end
