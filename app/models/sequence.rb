# frozen_string_literal: true

#
#  = Sequence Model
#
#  A nucleotide sequence associated with an Observation.
#  A Sequence must have: a Locus, either Bases and/or (Archive and Accession).
#  It may have Notes.
#
#  == Attributes
#
#  id::                unique numerical id, starting at 1.
#  observation::       associated Observation record
#  user::              user who created the Sequence
#  locus::             description of the locus (region) of the Sequence
#  bases::             nucleotides in FASTA format (description lines optional)
#  archive::           on-line database in which Sequence is archived
#  accession::         accession # in the Archive
#  notes::             free-form notes
#
#  == Class Methods
#
#  blast_url_prefix    part of url prepended to BLAST QUERY
#  mycoblast_url       url of MycoMap's BLAST tool (no QUERY param)
#  locus_width         Default # of chars (including diaresis) to truncate locus
#
#  == Instance Methods
#
#  accession_url       url of a search for accession
#  blast_url           url of NCBI page to create a BLAST report
#  blastable?          Can we easily create a blast_url for the Sequence?
#  can_destroy?        May this user destroy the Sequence?
#  deposit?            Does sequence have a deposit (both Archive && Accession)
#  format_name         name for orphaned objects
#  locus_width         Default # of chars (including diaresis) to truncate locus
#  unique_format_name  name for unorphaned objects
#
class Sequence < AbstractModel
  belongs_to :observation
  belongs_to :user

  after_create  :log_add_sequence
  after_update  :log_update_sequence
  after_destroy :log_destroy_sequence

  scope :order_by_default,
        -> { order_by(::Query::Sequences.default_order) }

  scope :observations,
        ->(ids) { where(observation_id: ids) }
  # Accepts a Name id (e.g. an autocompleter-matched selection) or a
  # bare string, matched as a substring against the observation's
  # Name#text_name -- "Galerina" (or "Galerin") finds every sequence
  # whose observation is identified to a Name in that genus.
  scope :name_has, lambda { |val|
    scope = joins(observation: :name)
    if val.to_s.match?(/\A\d+\z/)
      scope.merge(Name.where(id: val))
    else
      scope.merge(Name.text_name_has(val))
    end
  }
  scope :locus,
        ->(locus) { where(locus:) }
  scope :locus_has,
        ->(str) { search_columns(Sequence[:locus], str) }
  scope :archive,
        ->(archive) { where(archive:) }
  scope :accession,
        ->(accession) { where(accession:) }
  scope :accession_has,
        ->(str) { search_columns(Sequence[:accession], str) }
  scope :notes_has,
        ->(str) { search_columns(Sequence[:notes], str) }

  scope :pattern, lambda { |phrase|
    cols = Sequence[:locus].coalesce("") + Sequence[:archive].coalesce("") +
           Sequence[:accession].coalesce("") + Sequence[:notes].coalesce("")
    search_columns(cols, phrase)
  }

  scope :observation_query, lambda { |hash|
    joins(:observation).subquery(:Observation, hash)
  }

  # Eager-loads the show/edit page (sequence + its user + the obs
  # the sequence belongs to, rendered as a Grid::Box).
  def self.show_includes_tree
    [:user, { observation: Observation.grid_box_includes }]
  end

  # Index row links to the underlying observation; preload :user and
  # the obs name. Picked up by
  # `ApplicationController::Indexes#default_index_includes_for_model`.
  def self.index_includes_tree
    [:user, { observation: :name }]
  end

  scope :show_includes, -> { strict_loading.includes(show_includes_tree) }
  scope :index_includes, -> { strict_loading.includes(index_includes_tree) }

  ##############################################################################
  #
  #  :section: Matchers
  #
  ##############################################################################

  # Disable cop to allow better alignment/easier reading of regexps
  # rubocop:disable Layout/ExtraSpacing
  # matchers for bases
  BLANK_LINE_IN_MIDDLE = /(\s*)\S.*\n       # non-blank line
                          ^\s*\n            # followed by blank line
                          (\s*)\S/x         # and later non-whitespace character

  DESCRIPTION          = /\A>.*$/

  # nucleotide codes from http://www.bioinformatics.org/sms2/iupac.html
  # RuboCop 0.89.0 Style/RedundantRegexpEscape cop gives false positive.
  # (In Ruby a hyphen (-) in a character class is a metacharacter.)
  # rubocop:disable-next Style/RedundantRegexpEscape
  VALID_CODES          = /ACGTURYSWKMBDHVN.\-/i

  # FASTA allows interspersed numbers, whitespace. See https://goo.gl/NYbptK
  VALID_BASE_CHARS     = /#{VALID_CODES}\d\s/i
  INVALID_BASE_CHARS   = /[^#{VALID_BASE_CHARS}]/i
  # rubocop:enable Layout/ExtraSpacing

  ##############################################################################
  #
  #  :section: Formatting
  #
  ##############################################################################

  def format_name(_user = nil)
    locus.truncate(locus_width, separator: " ")
  end

  def unique_format_name(_user = nil)
    format_name + " (Sequence #{id || "?"})"
  end

  # Default number of characters (including diaresis) for truncating locus
  LOCUS_WIDTH = 24

  # wrapper around class method
  def locus_width
    LOCUS_WIDTH
  end

  ##############################################################################
  #
  #  :section: Other
  #
  ##############################################################################

  # Can we easily create a blast_url for the Sequence?
  #   ("easily" == without using 3d party API to get the BLAST QUERY parameter)
  def blastable?
    blastable_by_accession? || bases.present?
  end

  # Does using Accession as BLAST's QUERY parameter give a good BLAST report?
  # I.e., are the Archive's accession numbers == Genbank's accession numbers?
  # (UNITE Accessions are not in GenBank.)
  def blastable_by_accession?
    archive.present? && WebSequenceArchive.accession_blastable?(archive)
  end

  # url of NCBI page to set up BLAST for the Sequence
  def blast_url
    query =
      if blastable_by_accession?
        accession.gsub(/\s/, "")
      else
        bases_nucleotides
      end
    "#{blast_url_prefix}&QUERY=#{query}"
  end

  def self.blast_url_prefix
    "https://blast.ncbi.nlm.nih.gov/Blast.cgi?PROGRAM=blastn&" \
    "PAGE_TYPE=BlastSearch&LINK_LOC=blasthome&DATABASE=core_nt"
  end

  # convenience wrapper around class method of same name
  delegate :blast_url_prefix, to: :Sequence

  # MycoMap's BLAST tool — unlike NCBI, it has no query parameter to
  # pre-fill with a sequence/accession, so this is just a plain link
  # to the tool itself rather than a per-Sequence BLAST report.
  def self.mycoblast_url
    "https://mycomap.org/mycoblast"
  end

  # Just the nucleotide codes: no description, no digits, no whitespace
  def bases_nucleotides
    bases.sub(DESCRIPTION, "").gsub(/[\d\s]/, "")
  end

  def deposit?
    archive.present? && accession.present?
  end

  # url of a search for accession
  def accession_url
    "#{WebSequenceArchive.search_prefix(archive)}#{accession}"
  end

  # Wider than `can_edit?`: an observer can remove a sequence someone
  # else put on their Observation (a contaminant, a sample mix-up),
  # but can't rewrite another user's sequence.
  def can_destroy?(user)
    return false unless user

    user_id == user.id || observation&.user_id == user.id
  end

  ##############################################################################
  #
  #  :section: Logging
  #
  ##############################################################################

  protected

  def log_add_sequence
    observation.log(:log_sequence_added, user: user, name: log_name,
                                         touch: true)
  end

  def log_update_sequence
    if accession_added?
      observation.log(:log_sequence_accessioned, user: user,
                                                 type: :sequence.ti,
                                                 archive: archive,
                                                 touch: true)
    else
      observation.log(:log_sequence_updated, user: user, name: log_name,
                                             touch: false)
    end
  end

  # `current_user` is whoever destroyed it, who may be the observer
  # rather than the sequence's creator.
  def log_destroy_sequence
    observation.log(:log_sequence_destroyed, user: current_user || user,
                                             name: log_name, touch: true)
  end

  private

  def log_name
    "#{:sequence.ti} ##{id || "?"}"
  end

  def accession_added?
    accession_changed? && accession_was_blank? && accession.present?
  end

  def accession_changed?
    saved_changes[:accession].present?
  end

  def accession_was_blank?
    saved_changes[:accession].first.blank?
  end

  ##############################################################################
  #
  #  :section: Validation
  #
  ##############################################################################

  protected

  # Validations, in order that error messages should appear in flash
  validates :locus, :observation, :user, presence: true
  validates :archive, length: { maximum: 255 }
  validates :accession, length: { maximum: 255 }
  validate  :bases_or_deposit
  validate  :deposit_complete_or_absent
  validate  :unique_bases_for_obs, if: :bases?
  validate  :bases_blastable, if: :bases?
  validate  :unique_accession_for_obs

  # Valid Sequence must include bases &/or deposit (archive & accession)
  # because MO-sourced sequence information should not be secret
  def bases_or_deposit
    return if bases? || deposit?

    errors.add(:bases, :validate_sequence_bases_or_archive)
  end

  # Valid deposit must have both archive && accession or neither.
  # (One without the other is not useful.)
  def deposit_complete_or_absent
    return if archive.present? == accession.present?

    errors.add(:archive, :validate_sequence_deposit_complete)
  end

  # Valid Sequence should have unique bases
  # Prevents duplicate Sequences for the same Observation
  def unique_bases_for_obs
    return unless other_sequences_same_obs.any? do |other_sequence|
      other_sequence.bases_nucleotides == bases_nucleotides
    end

    errors.add(:bases, :validate_sequence_bases_unique)
  end

  # array of other Sequences in same Observation
  def other_sequences_same_obs
    return [] unless observation_id

    Sequence.where(observation_id:).where.not(id:).to_a
  end

  # Validate proper formatting of bases
  # See BLAST documentation (shortened url: https://goo.gl/NYbptK)
  # full url in WebSequenceArchive::blast_format_help
  def bases_blastable
    if blank_line_in_middle?
      errors.add(:bases, :validate_sequence_bases_blank_lines)
    end
    return unless bad_code_in_data?

    errors.add(:bases, :validate_sequence_bases_bad_codes)
  end

  def blank_line_in_middle?
    bases =~ BLANK_LINE_IN_MIDDLE
  end

  def bad_code_in_data?
    # remove any description line
    data = bases.sub(DESCRIPTION, "")
    data =~ INVALID_BASE_CHARS
  end

  # Valid Sequence cannnot have duplicate accessions
  # Prevents duplicate Sequences for the same Observation
  def unique_accession_for_obs
    return if accession.blank?
    return unless other_sequences_same_obs.any? do |sequence|
      sequence.accession == accession
    end

    errors.add(:bases, :validate_sequence_accession_unique)
  end
end
