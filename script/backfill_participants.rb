#!/usr/bin/env ruby
# frozen_string_literal: true

# Gives every User named as an Observation's collector a Participant,
# and links those Observations to it in the collected role. Then does
# the same for an ID By note linking a User, in the identified role.
# Then records how each of those people is written: their login and
# name, the collector text already linked to them, and Project aliases
# that all name the same User. Last, collector text with no link whose
# letters match one User's spelling ("keara_giannotti",
# "@Keara-Giannotti (iNat)") is linked to that User, and an iNat handle
# written on slips beside one collector name, once iNat confirms it,
# joins that name in a Participant (see Participant::SlipHandles).
# Other text is left as text until someone confirms who it is. Safe to re-run:
# existing Participants, spellings and links are kept.
#
# A link's source is "owner default" where the collector is the
# Observation's owner, since the record can't tell a default from a
# choice, and "entered" where it names someone else. The links are
# written in bulk and skip the change log, which would otherwise gain
# a row per Observation.
#
#   bin/rails runner script/backfill_participants.rb
#   bin/rails runner script/backfill_participants.rb --apply
class ParticipantBackfill
  # [observation id, user id] for each ID By note linking a User whose
  # Participant isn't yet linked to that Observation as identifier.
  class Identifiers
    def missing
      linked = ObservationParticipant.identified.
               joins(:participant).
               pluck(:observation_id, Participant[:user_id]).to_set
      candidates.reject { |pair| linked.include?(pair) }
    end

    private

    def candidates
      Observation.where(Observation[:notes].matches("%Field_Slip_ID_By%")).
        select(:id, :notes).find_each.filter_map do |obs|
          user = user_for(Observation.id_by_note(obs.notes))
          [obs.id, user.id] if user
        end
    end

    def user_for(text)
      ref = text.to_s[Observation::COLLECTOR_USER_MARKUP, 1]
      ref && Observation.user_by_login_or_name(ref.strip)
    end
  end

  # How each User with a Participant (or about to get one) is written:
  # login, name, "Name (login)", the collector text already linked to
  # them, and Project aliases that all name the same User.
  class UserSpellings
    SEVERAL = Project::ParticipantSuggestions::SEVERAL_PEOPLE
    KEY = Participant::NameMatch

    def users
      @users ||= User.where(id: user_ids).index_by(&:id)
    end

    # [user, spellings no Participant holds yet], each spelling wanted
    # by one User only.
    def wanted
      taken = ParticipantSpelling.pluck(:spelling).to_set { |t| fold(t) }
      texts_by_user.filter_map do |id, texts|
        fresh = texts.reject do |text|
          taken.include?(fold(text)) || by_fold[fold(text)].size > 1
        end
        [users[id], fresh] if fresh.any?
      end
    end

    # The one User a collector text names, by its letters, or as typed
    # when it is too short for that (initials).
    def user_for(text)
      key = KEY.key(text)
      return if KEY::STOP_KEYS.include?(key)

      ids = key.size >= KEY::MIN_KEY ? by_key[key] : by_fold[fold(text)]
      users[ids.first] if ids.size == 1
    end

    private

    def user_ids
      (Participant.where.not(user_id: nil).pluck(:user_id) +
       Observation.where.not(collector_user_id: nil).distinct.
         pluck(:collector_user_id) +
       unanimous_aliases.values).uniq
    end

    def texts_by_user
      @texts_by_user ||= raw_texts.transform_values { |list| tidy(list) }
    end

    def raw_texts
      texts = users.transform_values do |user|
        [user.login, user.name, user.unique_text_name]
      end
      linked_texts.each do |id, text|
        texts[id] << text unless text.strip.match?(KEY::GIVEN_NAME)
      end
      unanimous_aliases.each { |name, id| texts[id] << name }
      texts
    end

    def tidy(list)
      list.compact_blank.map { |text| ParticipantSpelling.normalize(text) }.
        grep_v(SEVERAL).uniq { |text| fold(text) }
    end

    def linked_texts
      Observation.where(collector_user_id: users.keys).
        where.not(collector: [nil, ""]).distinct.
        pluck(:collector_user_id, :collector)
    end

    # Alias name => User, for names every alias of that name points at
    # the same User.
    def unanimous_aliases
      @unanimous_aliases ||=
        ProjectAlias.where(target_type: "User").pluck(:name, :target_id).
        group_by { |name, _id| fold(name) }.
        filter_map do |_folded, rows|
          ids = rows.map(&:last).uniq
          [rows.first.first, ids.first] if ids.size == 1
        end.to_h
    end

    def by_fold = @by_fold ||= index_texts { |text| fold(text) }
    def by_key = @by_key ||= index_texts { |text| KEY.key(text) }

    def index_texts
      index = Hash.new { |hash, k| hash[k] = [] }
      texts_by_user.each do |id, texts|
        texts.each { |text| index[yield(text)] |= [id] }
      end
      index
    end

    def fold(text) = I18n.transliterate(text.to_s).downcase.squish
  end

  # Collector text with no link that names one User by its letters:
  # yields the text, the User and the Observations showing it.
  class KeyLinks
    def initialize(spellings)
      @spellings = spellings
    end

    def each
      unlinked.each do |text, obs_ids|
        next if UserSpellings::SEVERAL.match?(text) ||
                text.strip.match?(UserSpellings::KEY::GIVEN_NAME)

        user = @spellings.user_for(text)
        yield(text, user, obs_ids) if user
      end
    end

    private

    def unlinked = Participant.unlinked_collector_texts
  end

  USAGE = "Usage: bin/rails runner script/backfill_participants.rb [--apply]"
  BATCH = 1000
  PROGRESS_EVERY = 100

  def self.from_argv(argv)
    apply = argv.delete("--apply").present?
    abort("#{USAGE}\nUnrecognized: #{argv.join(" ")}") if argv.any?

    new(apply: apply)
  end

  def initialize(apply:)
    @apply = apply
    @new_users = Set.new
    @linked = 0
    @identified = 0
    @started = Time.zone.now
  end

  def run
    puts(@apply ? "APPLYING changes." : "DRY RUN.")
    backfill_collectors
    backfill_identifiers
    @spellings = UserSpellings.new
    backfill_spellings
    backfill_key_links
    backfill_slip_handles
    summarize
  end

  private

  def backfill_collectors
    user_ids = collector_user_ids
    puts("#{user_ids.size} Users are named as collectors.")
    User.where(id: user_ids).order(:id).each_with_index do |user, index|
      backfill(user)
      progress(index + 1, user_ids.size)
    end
  end

  def collector_user_ids
    Observation.where.not(collector_user_id: nil).distinct.
      order(:collector_user_id).pluck(:collector_user_id)
  end

  def backfill(user)
    participant = Participant.find_by(user_id: user.id)
    missing = unlinked_observations(user, participant)
    return if participant && missing.empty?

    count_new(user) unless participant
    @linked += missing.size
    puts("User #{user.id} (#{user.login}): Participant " \
         "#{participant ? participant.id : "new"}, " \
         "#{missing.size} Observations to link")
    write(user, participant, missing) if @apply
  end

  # [observation id, owner id] for this collector's Observations with no
  # collected link to the Participant yet.
  def unlinked_observations(user, participant)
    scope = Observation.where(collector_user_id: user.id)
    if participant
      linked = ObservationParticipant.collected.
               where(participant_id: participant.id).select(:observation_id)
      scope = scope.where.not(id: linked)
    end
    scope.order(:id).pluck(:id, :user_id)
  end

  def write(user, participant, missing)
    participant ||= Participant.for_user(user)
    now = Time.zone.now
    missing.each_slice(BATCH) do |rows|
      ObservationParticipant.insert_all(
        rows.map do |obs_id, owner_id|
          link(obs_id, owner_id, user, participant, now)
        end
      )
    end
  end

  def link(obs_id, owner_id, user, participant, now)
    source = owner_id == user.id ? :owner_default : :entered
    { observation_id: obs_id, participant_id: participant.id,
      role: ObservationParticipant.roles[:collected],
      source: ObservationParticipant.sources[source],
      created_at: now, updated_at: now }
  end

  def backfill_identifiers
    rows = Identifiers.new.missing.group_by(&:last)
    User.where(id: rows.keys).order(:id).each do |user|
      backfill_identified(user, rows[user.id].map(&:first))
    end
  end

  def backfill_identified(user, obs_ids)
    count_new(user)
    @identified += obs_ids.size
    puts("User #{user.id} (#{user.login}): #{obs_ids.size} ID By notes to link")
    write_identified(user, obs_ids) if @apply
  end

  # Once per User, though a dry run reaches the same new one twice.
  def count_new(user)
    return if Participant.exists?(user_id: user.id) ||
              @new_users.include?(user.id)

    @new_users << user.id
  end

  def write_identified(user, obs_ids)
    participant = Participant.for_user(user)
    now = Time.zone.now
    rows = obs_ids.map do |obs_id|
      { observation_id: obs_id, participant_id: participant.id,
        role: ObservationParticipant.roles[:identified],
        source: ObservationParticipant.sources[:entered],
        created_at: now, updated_at: now }
    end
    rows.each_slice(BATCH) { |batch| ObservationParticipant.insert_all(batch) }
  end

  def backfill_spellings
    added = 0
    @spellings.wanted.each do |user, texts|
      added += texts.size
      write_spellings(user, texts) if @apply
    end
    @spelled = added
  end

  def write_spellings(user, texts)
    participant = Participant.for_user(user)
    PaperTrail.request(enabled: false) do
      texts.each { |text| participant.add_spelling_unless_taken(text) }
    end
  end

  def backfill_key_links
    @key_linked = 0
    KeyLinks.new(@spellings).each do |text, user, obs_ids|
      @key_linked += obs_ids.size
      puts("#{text.inspect} => User #{user.id} (#{user.login}): " \
           "#{obs_ids.size} Observations")
      write_key_links(user, obs_ids) if @apply
    end
  end

  def write_key_links(user, obs_ids)
    participant = Participant.for_user(user)
    Observation.where(id: obs_ids).find_each do |obs|
      Observation::ParticipantSync.new(obs).assign!([participant])
    end
  end

  # iNat handles written on slips beside a collector name; see
  # Participant::SlipHandles.
  def backfill_slip_handles
    @handles = Hash.new(0)
    @handle_linked = 0
    matcher = Participant::SlipHandles.new
    matcher.results.sort_by(&:handle).each do |result|
      @handles[result.action] += 1
      puts(describe_handle(result))
      next if result.action == :review

      @handle_linked += result.obs_ids.size
      matcher.apply(result) if @apply
    end
  end

  def describe_handle(result)
    ids = result.obs_ids
    if result.action == :review
      return "@#{result.handle}: review, #{result.note} " \
             "(Observations #{ids.first(10).join(", ")})"
    end

    "@#{result.handle} => #{result.action} #{result.name.inspect}, " \
      "spellings #{result.spellings.join(" / ")}, " \
      "#{ids.size} Observations to link"
  end

  def progress(done, total)
    return unless (done % PROGRESS_EVERY).zero?

    elapsed = (Time.zone.now - @started).round
    warn("#{done}/#{total} Users, #{elapsed}s, #{@linked} links so far")
  end

  def summarize
    verb = @apply ? "Created" : "Would create"
    puts("#{verb} #{@new_users.size} Participants, " \
         "#{@apply ? "linked" : "link"} #{@linked} collectors and " \
         "#{@identified} ID By notes, " \
         "#{@apply ? "added" : "add"} #{@spelled} spellings and " \
         "#{@apply ? "linked" : "link"} #{@key_linked} Observations " \
         "by spelling.")
    puts("Slip handles: #{@handles[:create]} new Participants, " \
         "#{@handles[:user] + @handles[:participant]} existing, " \
         "#{@handle_linked} Observations, #{@handles[:review]} to review.")
    return if @apply

    puts("Dry run - nothing written. To apply: " \
         "bin/rails runner script/backfill_participants.rb --apply")
  end
end

ParticipantBackfill.from_argv(ARGV.dup).run if $PROGRAM_NAME == __FILE__
