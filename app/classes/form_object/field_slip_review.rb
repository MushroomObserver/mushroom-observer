# frozen_string_literal: true

# One reviewer's pass over a machine-read field slip (see
# FieldSlipExtract). Each row pairs what the model read with what the
# observation currently holds, so the form can show both and the
# reviewer decides per field.
#
# `use`/`value` submit as top-level param hashes keyed by the slip's own
# field labels rather than under this object's namespace: the labels are
# the extract's keys ("Field Slip Code", "MycoMap Voucher Number"), not
# attributes of anything, and keying the params by them keeps the
# controller's read a straight lookup against the extract's template.
class FormObject::FieldSlipReview < FormObject::Base
  Row = Data.define(:field, :extracted, :current, :confidence, :savable,
                    :editable, :role, :suggested_from, :changes,
                    :usable, :checks, :read_as) do
    # Nothing to decide when the model read nothing.
    def blank? = extracted.to_s.strip.empty?

    # Both sides present and different. Marked in the table so the eye
    # lands on it, but NOT unticked -- see `default_use?`.
    def conflict?
      return false if blank? || !savable || !changes
      return false if current.to_s.strip.empty?

      current.to_s.strip != extracted.to_s.strip
    end

    # The read says what the Observation already holds, perhaps written
    # another way ("TFE" for its ID-by User), so saving it does nothing
    # and the form offers no tick box. A read the save could not use
    # (`usable` false) agrees with nothing.
    def matches?
      savable && usable && !changes && suggested_from.nil? &&
        !doubted?
    end

    # An iNat number ReadChecks doubts is offered for correction, even
    # when the Observation holds it: the held copy may come from this
    # read.
    def doubted? = checks.any? { |check| check.kind.to_s.start_with?("inat_") }

    # A value ticks when it would change the Observation (`changes`, from
    # FieldSlip::ReadScore), conflicts included: on the Observations this
    # serves, the existing values are mostly the create form's defaults
    # (today's date, the owner as collector, the Project's catch-all
    # Location), and both values stay on screen. A value moved from
    # another field (`suggested_from`) starts clear unless it is an
    # unbroken iNat id: a separator in it may be a misread digit.
    def default_use?
      savable && present? && changes && read_as.nil? &&
        (suggested_from.nil? || UNBROKEN_INAT_ID.match?(extracted.to_s))
    end

    def name_row? = role == :name
    def location_row? = role == :location
    def inat_row? = role == :inat
    def code_row? = role == :code

    # Both get a labelled section rather than a table cell: an
    # autocompleter only renders its dropdown and hidden id field when
    # it has a label. A matching locality needs no autocompleter, so it
    # stays in the table.
    def own_section? = name_row? || (location_row? && !matches?)
  end

  attribute :rows, default: -> { [] }
  # Whether the ID as read already resolves to a Name MO holds. Drives
  # the name tick box: a known name is safe to propose unreviewed, an
  # unknown one is an explicit decision to create something.
  attribute :name_known, default: false
  # The Naming on the Observation the ID as read names, when it names
  # one, so proposing it again would change nothing.
  attribute :name_proposed, default: nil
  # The Location the written abbreviation obviously means, when the
  # project is already using exactly one that matches.
  attribute :location_suggestion, default: nil
  # The Location the Observation is at now, when it has one rather
  # than only a place name.
  attribute :current_location, default: nil
  # Whether the template's iNat-codes field holds an iNaturalist
  # observation id.
  attribute :inat_code, default: false

  # Eight or nine digits read into some other field, which the reading
  # may have broken up ("Photo 3873/4240"): probably an iNat id written
  # outside its box. A longer run of digits is something else.
  MISPLACED_INAT_ID =
    %r{(?<!\d)(?<!\d[\s/\-–])\d(?:[\s/\-–]?\d){7,8}(?![\s/\-–]?\d)}
  UNBROKEN_INAT_ID = /\A\d{8,9}\z/
  # "2026-08-15" or "2026/08/15" is a date; an unbroken 20260815 may
  # still be an iNat id.
  DATE_SHAPED = %r{\A(?:19|20)\d\d([-/])(?:0[1-9]|1[0-2])
                   \1(?:0[1-9]|[12]\d|3[01])\z}x
  # A common way of writing a long number ("387 307 044"), so the spaces
  # are no misread digits.
  GROUPED_INAT_ID = /\A\d{2,3}(?: \d{3}){2}\z/

  def self.build(extract:, observation:, user: nil)
    template = extract.template
    suggestion = misplaced_inat_id(extract, template)
    score = FieldSlip::ReadScore.new(extract)
    new(name_known: name_known?(extract, template, user),
        name_proposed: score.proposed_name,
        location_suggestion: extract.location_suggestion,
        current_location: observation.location,
        inat_code: suggestion.present? || template.inat_code?(
          extract.value_for(template.inat_codes_field)
        ),
        rows: with_likely_inat(
          with_suggestion(rows_for(extract, template, observation, score),
                          suggestion)
        ))
  end

  # The fields whose read would change the Observation: anything
  # ReadScore finds other than the same value written another way.
  def self.changing_fields(score)
    score.differences.reject { |diff| diff.kind == :format }.map(&:field)
  end

  def self.rows_for(extract, template, observation, score)
    attachable = code_attachable?(extract, template, observation)
    flags = change_flags(template, score)
    template.fields.map do |field, target|
      code = field == template.code_field
      Row.new(field: field, extracted: extract.value_for(field),
              current: current_value(observation, target, code: code),
              confidence: extract.confidence_for(field),
              **write_flags(template, field, target, code && attachable),
              role: role_for(template, field), suggested_from: nil,
              checks: score.checks.for_field(field), read_as: nil,
              **flags.call(field, code))
    end
  end

  # A coordinate saves only with its pair, so when one changes, both
  # are offered.
  def self.change_flags(template, score)
    changing = changing_fields(score)
    coords = template.fields.select { |_, t| [:lat, :lng].include?(t) }.keys
    changing |= coords if changing.intersect?(coords)
    unusable = score.unusable_fields
    lambda do |field, code|
      { changes: code || changing.include?(field),
        usable: unusable.exclude?(field) }
    end
  end

  def self.write_flags(template, field, target, attachable_code)
    { savable: !target.nil? || attachable_code,
      editable: !target.nil? || field == template.name_field ||
        attachable_code }
  end

  # The iNat row shows the misplaced id as read, since a separator in it
  # may be a misread digit ("3873/4240" was 387314240), unless it is
  # grouped in threes, which is shown joined up.
  def self.with_suggestion(rows, suggestion)
    return rows unless suggestion

    value = suggestion[:value]
    value = value.delete(" ") if GROUPED_INAT_ID.match?(value)
    rows.map do |row|
      next row unless row.inat_row?

      row.with(extracted: value, suggested_from: suggestion[:field],
               changes: stored_inat_code(row.current) != value)
    end
  end

  # A doubted iNat number one digit from a single copy on the Project
  # is shown corrected, with what was read beside it.
  def self.with_likely_inat(rows)
    rows.map do |row|
      near = row.checks.filter_map(&:suggestion).first
      next row unless row.inat_row? && near&.one?

      row.with(extracted: near.first, read_as: row.extracted, changes: true)
    end
  end

  # The Observation may hold the iNat id as the link the save writes.
  def self.stored_inat_code(current)
    FieldSlipNotesBuilder.inat_code(current.to_s.strip)
  end

  # Only offered while the iNat field itself reads blank, so nothing the
  # slip says there is ever displaced. Looks in the fields that land in
  # the notes, other than dates: dates and coordinates hold digit runs
  # of their own, and an ISO date ("2026-08-15") reads as eight digits,
  # so one written in another field is passed over too.
  def self.misplaced_inat_id(extract, template)
    return nil if extract.value_for(template.inat_codes_field).present?

    template.fields.each do |field, target|
      next unless searched_for_inat_id?(field, target)

      raw = inat_id_in(extract.value_for(field))
      return { field: field, value: raw } if raw
    end
    nil
  end

  def self.searched_for_inat_id?(field, target)
    target.to_s.start_with?("notes.") && !field.match?(/\bdate\b/i)
  end

  def self.inat_id_in(text)
    text.to_s.scan(MISPLACED_INAT_ID).find { |raw| !DATE_SHAPED.match?(raw) }
  end

  # Ticking the read code applies it. That does something in three
  # cases: the observation has no occurrence (attach the slip), its
  # occurrence carries no field slip -- the state a reflection's
  # Edit-companion is created in -- (attach onto that shared
  # occurrence), or the code names a slip on a DIFFERENT occurrence
  # (merge the two). It does nothing only when the observation's
  # occurrence already holds the slip, so no tick is offered then.
  def self.code_attachable?(extract, template, observation)
    code = extract.value_for(template.code_field).to_s.strip
    return false if code.blank?
    return true if observation.occurrence_id.nil?
    return true if observation.occurrence&.field_slip.nil?

    code_on_other_occurrence?(code, observation)
  end

  # The read code names a slip already sitting on a different
  # occurrence -- ticking it merges the two.
  def self.code_on_other_occurrence?(code, observation)
    slip = FieldSlip.find_by(code: code.upcase)
    slip&.occurrence.present? &&
      slip.occurrence.id != observation.occurrence_id
  end

  def self.role_for(template, field)
    case field
    when template.code_field then :code
    when template.name_field then :name
    when template.location_field then :location
    when template.inat_codes_field then :inat
    end
  end

  # Asks the resolver the same question saving will: would proposing
  # this right now succeed without a create-the-name round-trip? Pure
  # lookup -- the resolver only creates on an explicit approved_name.
  def self.name_known?(extract, template, user)
    return false unless user

    given = extract.value_for(template.name_field).to_s.strip
    return false if given.blank?

    resolver = Naming::NameResolver.new(user, given_name: given)
    resolver.success && resolver.name.present?
  end

  # What the observation holds today for the column or notes key this
  # slip field maps to, or its attached slip for the code field. nil for
  # the other review-only fields.
  def self.current_value(observation, target, code: false)
    return observation.field_slip&.code if code
    return nil if target.nil?

    key = target.to_s
    return observation.notes.to_h[key.delete_prefix("notes.").to_sym] if
      key.start_with?("notes.")

    observation.send(target == :place_name ? :where : target)
  end

  def rows_to_show = rows.compact_blank.reject(&:own_section?)

  def name_row = rows.find(&:name_row?)
  def location_row = rows.find(&:location_row?)

  # What to put in the Locality box: the suggested full name when there
  # is one, since accepting it should cost nothing, but the reviewer
  # still sees what the slip actually said in the flag above.
  def location_value
    location_suggestion&.name.presence || location_row&.extracted
  end
end
