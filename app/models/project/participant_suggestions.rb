# frozen_string_literal: true

# Groups a Project's unresolved collector strings into suggested
# matches for its collector review. A string joins the person a known
# spelling names, or else the first person on the roster it seems to
# name: through a Project alias, an iNat handle, the same name written
# differently, or a surname spelled nearly alike.
# Strings that name no one on the roster are grouped by surname. Pairs
# an admin marked as different people are kept apart.
class Project::ParticipantSuggestions
  REASONS = [:alias, :inat, :name, :similar].freeze
  NAME = Participant::NameMatch
  # "Beth and Andrew Karwowski", "Smith, Jones"
  # "/" separates people, except in "w/".
  SEVERAL_PEOPLE = %r{\s(?:and|&)\s|[,;+]|(?<!\bw)/}i

  Group = Struct.new(:candidate, :reason, :texts) do
    def observation_count = texts.sum(&:last)

    # One string naming several people, to split rather than confirm.
    def several_people?
      texts.one? && texts.first.first.match?(SEVERAL_PEOPLE)
    end

    # The commonest spelling naming one person, without the marks iNat
    # and slips add, for the name of a new Participant.
    def default_name
      single = texts.reject { |text, _count| text.match?(SEVERAL_PEOPLE) }
      text, _count = (single.presence || texts).max_by do |name, count|
        [count, name.split.size, name.size]
      end
      NAME.clean(text)
    end
  end

  def initialize(roster)
    @roster = roster
    @distinct = ParticipantDistinction.pairs_among(all_names)
  end

  # "Beth and Andrew Karwowski" => ["Beth Karwowski", "Andrew Karwowski"]
  def self.names_in(text)
    parts = text.split(SEVERAL_PEOPLE).map(&:squish).compact_blank
    surname = parts.last.split.last if parts.last.to_s.split.size > 1
    parts.map do |part|
      part.include?(" ") || !surname ? part : "#{part} #{surname}"
    end
  end

  # Strings naming several people come last, one to a group.
  def groups
    several, single = @roster.unresolved.sort.partition do |text, _count|
      text.match?(SEVERAL_PEOPLE)
    end
    group_single(single) +
      several.map { |text_count| Group.new(nil, nil, [text_count]) }
  end

  private

  def group_single(texts)
    matched = {}
    unmatched = []
    texts.each do |text, count|
      candidate, reason = candidate_for(text)
      next unmatched << [text, count] unless candidate

      (matched[row_key(candidate)] ||= Group.new(candidate, reason, [])).
        texts << [text, count]
    end
    matched.values + group_unmatched(unmatched)
  end

  def all_names
    @roster.unresolved.keys + @roster.rows.flat_map { |row| names_of(row) }
  end

  def names_of(row)
    [row.name, *row.participant&.spellings&.map(&:spelling)]
  end

  def row_key(row)
    row.participant ? "p#{row.participant.id}" : "u#{row.user.id}"
  end

  def candidate_for(text)
    known = known_row(text)
    return [known, :known] if known

    REASONS.each do |reason|
      row = @roster.rows.find { |r| match?(reason, text, r) }
      return [row, reason] if row
    end
    nil
  end

  # The roster row, or a row of its own, for the Participant a spelling
  # names.
  def known_row(text)
    part = Participant.matching(text)
    return unless part && !distinct?(text, part.name)

    @roster.rows.find { |row| row.participant == part } ||
      (@known_rows ||= {})[part.id] ||=
        Project::ParticipantRoster::Row.new(part, part.user, 0, 0)
  end

  def match?(reason, text, row)
    return false if distinct?(text, row.name)

    case reason
    when :alias then alias_match?(text, row)
    when :inat then inat_match?(text, row)
    when :name then names_of(row).any? { |n| same?(text, n) }
    else names_of(row).any? { |n| similar?(text, n) }
    end
  end

  def same?(text, name)
    text.casecmp?(name) || Participant::NameMatch.same_person?(text, name)
  end

  def similar?(text, name)
    NAME.similar?(text, name) && NAME.givens_compatible?(text, name)
  end

  def alias_match?(text, row)
    user = @roster.alias_users[text.downcase]
    user.present? && row.account == user
  end

  def inat_match?(text, row)
    handle = Participant::NameMatch.handle_in(text)
    handle.present? && row.inat_handle.to_s.casecmp?(handle)
  end

  def distinct?(one, two)
    @distinct.include?(ParticipantDistinction.pair(one, two))
  end

  def group_unmatched(texts)
    texts.each_with_object([]) do |(text, count), groups|
      group = groups.find { |g| joins?(g, text) }
      group ||= Group.new(nil, nil, []).tap { |g| groups << g }
      group.texts << [text, count]
    end
  end

  def joins?(group, text)
    group.texts.all? do |other, _count|
      !distinct?(text, other) &&
        (same?(text, other) || similar?(text, other))
    end
  end
end
