# frozen_string_literal: true

# One individual who takes part in collecting or identifying
# Observations, site-wide. A Participant has at most one MO account and
# at most one iNat handle (the User's, when there is an account), and
# holds the spellings seen for them. Any User may edit one; hiding
# replaces deleting, and every change goes in the change log.
class Participant < AbstractModel
  include NormalizesInatUsername

  belongs_to :user, optional: true
  belongs_to :merged_into, class_name: "Participant", optional: true

  has_many :spellings, -> { order(:spelling) },
           class_name: "ParticipantSpelling", dependent: :destroy,
           inverse_of: :participant
  has_many :observation_participants, dependent: :destroy
  has_many :observations, through: :observation_participants
  has_many :participant_versions, dependent: nil

  after_create :add_standard_spellings

  has_paper_trail(versions: { class_name: "ParticipantVersion" },
                  meta: { participant_id: :id, note: :log_note,
                          moved_links: :log_moved_links },
                  ignore: [:updated_at])

  # The note a hide, unhide, merge or split writes to the log, and the
  # links a merge or split moved.
  attr_accessor :log_note, :log_moved_links

  validates :name, presence: true, length: { maximum: 255 }
  validates :user_id, uniqueness: true, allow_nil: true
  validates :inat_username, uniqueness: true, allow_nil: true
  validate :inat_username_not_on_a_user

  scope :visible, -> { where(hidden: false) }
  scope :hidden, ->(bool = true) { where(hidden: bool) }
  scope :name_has, ->(str) { search_columns(Participant[:name], str) }
  scope :pattern, lambda { |str|
    spelled = ParticipantSpelling.
              where(ParticipantSpelling[:spelling].matches("%#{str}%")).
              select(:participant_id)
    where(id: name_has(str).select(:id)).or(where(id: spelled))
  }
  scope :order_by_default, -> { order(:name, :id) }

  def self.show_includes
    includes(:user, :spellings, :merged_into)
  end

  # The Participant linked to an account, created on first use.
  def self.for_user(user)
    find_by(user_id: user.id) ||
      create!(user: user, name: user.name.presence || user.login)
  end

  # The Participant a spelling, name or iNat handle names, following
  # merges. Failing an exact match, a spelling with the same letters
  # ("keara_giannotti" for "Keara Giannotti").
  def self.matching(text)
    text = ParticipantSpelling.normalize(text)
    return if text.blank?

    participant = ParticipantSpelling.find_by(spelling: text)&.participant
    participant ||= find_by(name: text) || find_by(inat_username: text)
    (participant || matching_key(text))&.current
  end

  def self.matching_key(text)
    key = NameMatch.key(text)
    return if key.size < NameMatch::MIN_KEY ||
              NameMatch::STOP_KEYS.include?(key)

    owners = where(id: ParticipantSpelling.where(match_key: key).
                       select(:participant_id)).to_a
    owners.size > 1 ? most_observed(owners) : owners.first
  end

  # A new Participant for a name typed on the Observation form, holding
  # it as a spelling. Text naming several people gets none: it stays
  # text for a Project admin to split.
  def self.create_for_name(text)
    text = ParticipantSpelling.normalize(text)
    return if text.blank?
    return if Project::ParticipantSuggestions::SEVERAL_PEOPLE.match?(text)

    participant = create!(name: text)
    participant.add_spelling(text)
    participant
  end

  # collector text => [observation ids], for Observations whose
  # collector is text with no Participant linked yet.
  def self.unlinked_collector_texts
    Observation.where(collector_user_id: nil).
      where.not(collector: [nil, ""]).
      where.not(id: ObservationParticipant.collected.select(:observation_id)).
      order(:id).pluck(:collector, :id).
      group_by(&:first).transform_values { |rows| rows.map(&:last) }
  end

  # Of several candidates, the one linked to the most Observations.
  def self.most_observed(candidates)
    counts = ObservationParticipant.where(participant: candidates).
             group(:participant_id).count
    candidates.max_by { |participant| counts[participant.id].to_i }
  end

  # This Participant, or the one it was merged into.
  def current
    seen = []
    participant = self
    while participant.merged_into && seen.exclude?(participant.id)
      seen << participant.id
      participant = participant.merged_into
    end
    participant
  end

  def format_name = name
  def unique_format_name = "#{name} (#{id})"

  def inat_handle
    user ? user.inat_username : inat_username
  end

  # The collector text an Observation shows for this Participant: the
  # User's form when there is an account, so the text and the
  # Observation's linked User agree.
  def collector_text
    user ? user.unique_text_name : name
  end

  # Raises when another Participant holds the spelling.
  def add_spelling(text)
    text = ParticipantSpelling.normalize(text)
    return if text.blank? || spellings.any? { |s| s.spelling.casecmp?(text) }

    spellings.create!(spelling: text)
  end

  # Leaves a spelling another Participant holds with it.
  def add_spelling_unless_taken(text)
    text = ParticipantSpelling.normalize(text)
    return if text.blank? || ParticipantSpelling.exists?(spelling: text)

    spellings.create!(spelling: text)
  end

  # How the person's name, and their account's login and name, are
  # written.
  def standard_spellings
    [name, user&.login, user&.name, user&.unique_text_name].compact_blank.uniq
  end

  # Anyone logged in may edit; the log is the safeguard.
  def can_edit?(user)
    user.present?
  end

  def set_user_and_autolog; end

  # Saves with a log entry of this kind, even when no field changed.
  # paper_trail dates a forced entry by updated_at, so that moves too.
  def save_event!(event, note:, moved: nil)
    validate!
    self.updated_at = Time.current
    self.log_note = note
    self.log_moved_links = moved
    self.paper_trail_event = event
    paper_trail.save_with_version(in_after_callback: true)
  ensure
    self.paper_trail_event = nil
    self.log_moved_links = nil
  end

  def hide!(note:)
    toggle_hidden!(true, "hide", note)
  end

  def unhide!(note:)
    toggle_hidden!(false, "unhide", note)
  end

  private

  # Part of creating the Participant, so not a change of its own.
  def add_standard_spellings
    PaperTrail.request(enabled: false) do
      standard_spellings.each { |text| add_spelling_unless_taken(text) }
    end
  end

  def toggle_hidden!(hidden, event, note)
    self.hidden = hidden
    self.log_note = note
    self.paper_trail_event = event
    save!
  ensure
    self.paper_trail_event = nil
  end

  def inat_username_not_on_a_user
    return if inat_username.blank?

    errors.add(:inat_username, :taken) if user_id ||
                                          User.exists?(inat_username:)
  end
end
