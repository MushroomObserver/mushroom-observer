# frozen_string_literal: true

# Groups a Project's unresolved collector strings into suggested
# matches for its Participants tab. A string joins the first person on
# the roster it seems to name: through a Project alias, an iNat handle,
# the same name written differently, or a surname spelled nearly alike.
# Strings that name no one on the roster are grouped by surname. Pairs
# an admin marked as different people are kept apart.
class Project::ParticipantSuggestions
  REASONS = [:alias, :inat, :name, :similar].freeze
  # "Beth and Andrew Karwowski", "Smith, Jones"
  SEVERAL_PEOPLE = /\s(?:and|&)\s|[,;+]/i

  Group = Struct.new(:candidate, :reason, :texts) do
    def observation_count = texts.sum(&:last)

    # The fullest spelling naming one person, for the name of a new
    # Participant.
    def default_name
      names = texts.map(&:first)
      single = names.grep_v(SEVERAL_PEOPLE).presence || names
      single.max_by { |text| [text.split.size, text.size] }
    end
  end

  def initialize(roster)
    @roster = roster
    @distinct = ParticipantDistinction.pairs_among(all_names)
  end

  def groups
    matched = {}
    unmatched = []
    @roster.unresolved.sort.each do |text, count|
      candidate, reason = candidate_for(text)
      next unmatched << [text, count] unless candidate

      (matched[candidate] ||= Group.new(candidate, reason, [])).
        texts << [text, count]
    end
    matched.values + group_unmatched(unmatched)
  end

  private

  def all_names
    @roster.unresolved.keys + @roster.rows.flat_map { |row| names_of(row) }
  end

  def names_of(row)
    [row.name, *row.participant&.spellings&.map(&:spelling)]
  end

  def candidate_for(text)
    REASONS.each do |reason|
      row = @roster.rows.find { |r| match?(reason, text, r) }
      return [row, reason] if row
    end
    nil
  end

  def match?(reason, text, row)
    return false if distinct?(text, row.name)

    case reason
    when :alias then alias_match?(text, row)
    when :inat then inat_match?(text, row)
    when :name then names_of(row).any? { |n| same?(text, n) }
    else names_of(row).any? { |n| Participant::NameMatch.similar?(text, n) }
    end
  end

  def same?(text, name)
    text.casecmp?(name) || Participant::NameMatch.same_person?(text, name)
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
        (same?(text, other) || Participant::NameMatch.similar?(text, other))
    end
  end
end
