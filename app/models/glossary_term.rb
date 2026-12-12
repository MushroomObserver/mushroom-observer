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
  before_validation :strip_image_macro_from_description
  after_save :attach_images_recovered_from_macro

  # One editor's historical workaround (#5682) for the lack of a
  # proper image-attach UI: an inline Textile `!image ID!` macro
  # (parsed by Textile#convert_embedded_image_links_to_textile!),
  # almost always preceded by a run of literal `<br>` tags for manual
  # spacing. Captures the image id.
  IMAGE_MACRO = %r{!image\s+(?:\w+/)?(\d+)!}
  IMAGE_MACRO_WITH_BR = %r{(?:<br\s*/?>\s*)*#{IMAGE_MACRO}\s*}i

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

  # Image ids this save recovered from an `!image!` macro in
  # `description` and attached -- empty unless the macro was present.
  # The controller flashes about it when non-empty.
  attr_reader :recovered_image_ids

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

  def remove_image(image)
    images.delete(image) if images.member?(image)
    return unless thumb_image == image

    self.thumb_image = images.first
    save
  end

  def other_images
    images.where.not(id: thumb_image_id)
  end

  ##############################################################################

  private

  def must_have_description_or_image
    return if description.present? || thumb_image.present?

    errors.add(:base, :glossary_error_description_or_image)
  end

  def strip_image_macro_from_description
    @recovered_image_ids = []
    return if description.blank?

    self.description = description.gsub(IMAGE_MACRO_WITH_BR) do
      @recovered_image_ids << Regexp.last_match(1).to_i
      ""
    end.rstrip
  end

  # Runs after the strip above, once the term itself has an id to
  # attach images to. `add_image` already writes the join row
  # directly; only a changed `thumb_image_id` still needs persisting,
  # done via `update_column` (not `save`) to avoid a second pass
  # through these same callbacks.
  def attach_images_recovered_from_macro
    return if recovered_image_ids.blank?

    thumb_was_nil = thumb_image_id.nil?
    Image.where(id: recovered_image_ids).find_each { |image| add_image(image) }
    update_column(:thumb_image_id, thumb_image_id) if
      thumb_was_nil && thumb_image_id
  end
end
