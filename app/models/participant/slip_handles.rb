# frozen_string_literal: true

# iNat handles written on field slips beside a collector's name
# ("Steven Bergey" with "inat @mushycarrots 387213088"): two ways of
# writing one person, which is what makes a Participant worth having.
# A handle no MO User holds is checked on iNat before anything is built
# from it, since a slip read can garble one ("nbyssl" for "abyssal").
#
# Each handle resolves to one Result:
#   :user        -- an MO User is the person; their Participant gains
#                   the slip's spellings.
#   :participant -- a Participant already holds the handle or the name.
#   :create      -- a new Participant with the name and the handle.
#   :review      -- left for a person, with the reason in `note`.
#
# A name a letter or two off the person's ("Lyla R. Meadow" for "Lyla R.
# Meader") is a misread: its Observations are linked, since the handle
# says who collected them, but it is not kept as a spelling.
class Participant::SlipHandles
  # "@mushycarrots", "@ trwight", "iNat: @nbyssl" -- not an email.
  AT_HANDLE = /(?<![\w.])@\s?([a-z][\w-]{2,39})/i
  # "inat mushycarrots 387213088"
  WORD_HANDLE = /\binat:?\s+([a-z][\w-]{2,39})\s+\d{6,}/i
  NOTE_KEYS = [:Other_Codes, :iNaturalist].freeze
  # Words a slip writes beside a handle, not handles.
  STOP_HANDLES = %w[inat inaturalist mo].freeze
  KEY = Participant::NameMatch
  SEVERAL = Project::ParticipantSuggestions::SEVERAL_PEOPLE
  # A handle iNat doesn't know this close to one MO knows is probably a
  # misread of it.
  NEAR_EDITS = 2
  # Below this share of the slips, the commonest name isn't settled.
  DOMINANT = 2.0 / 3

  # names: name as written => [observation ids]; users: id of a User
  # someone linked as collector => [observation ids].
  Evidence = Data.define(:names, :users) do
    def obs_ids = (names.values + users.values).flatten.uniq
  end
  Result = Data.define(:handle, :action, :name, :login, :target,
                       :spellings, :obs_ids, :note)

  # `lookup` answers like Participant::InatAccount#find.
  def initialize(lookup: Participant::InatAccount.new)
    @lookup = lookup
  end

  def results
    @results ||= handles.map { |handle, found| resolve(handle, found) }
  end

  # Creates or finds the Participant, adds the spellings and links the
  # Observations whose collector text names it.
  def apply(result)
    participant = participant_for(result)
    return unless participant

    PaperTrail.request(enabled: false) do
      result.spellings.each do |text|
        participant.add_spelling_unless_taken(text)
      end
    end
    Observation.where(id: result.obs_ids).find_each do |obs|
      Observation::ParticipantSync.new(obs).assign!([participant])
    end
    participant
  end

  # handle (lowercase) => Evidence.
  def handles
    @handles ||= collect_handles
  end

  private

  def collect_handles
    found = {}
    candidates.each { |obs| record(found, obs) }
    found
  end

  def record(found, obs)
    name = slip_name(obs)
    handles_on(obs).each do |handle|
      evidence = found[handle] ||= Evidence.new(names: {}, users: {})
      list = evidence_list(evidence, obs, name, handle)
      list&.push(obs.id)
    end
  end

  # Where this slip counts: under the User someone linked, under the
  # name written, or nowhere.
  def evidence_list(evidence, obs, name, handle)
    if entered_user?(obs)
      evidence.users[obs.collector_user_id] ||= []
    elsif usable_name?(name, handle)
      evidence.names[name] ||= []
    end
  end

  def candidates
    Observation.where(Observation[:notes].matches("%@%").
                      or(Observation[:notes].matches("%inat %")).
                      or(Observation[:collector].matches("%@%"))).
      select(:id, :user_id, :notes, :collector, :collector_user_id).
      find_each
  end

  def handles_on(obs)
    texts = NOTE_KEYS.map { |key| obs.notes.to_h[key].to_s }
    texts << obs.collector.to_s
    texts.flat_map { |text| text.scan(AT_HANDLE) + text.scan(WORD_HANDLE) }.
      flatten.map(&:downcase).uniq - STOP_HANDLES
  end

  # A User linked as collector who isn't the owner: someone chose them.
  # The owner is often only the create form's default.
  def entered_user?(obs)
    obs.collector_user_id && obs.collector_user_id != obs.user_id
  end

  def slip_name(obs)
    return nil if obs.collector_user_id

    text = obs.collector.to_s.gsub(AT_HANDLE, " ")
    KEY.without_handle(text).squish.presence
  end

  def usable_name?(name, handle)
    key = KEY.key(name)
    name.present? && !SEVERAL.match?(name) &&
      !name.match?(KEY::GIVEN_NAME) && key != KEY.key(handle) &&
      STOP_HANDLES.exclude?(key)
  end

  def resolve(handle, found)
    user = User.find_by(inat_username: handle)
    return resolve_user(handle, user, found) if user

    inat = @lookup.find(handle)
    return review(handle, found, missing_note(handle, found)) if
      inat == :missing
    return review(handle, found, "iNat lookup failed") if inat == :failed

    resolve_inat(inat, found)
  end

  # iNat knows the handle: an MO User with that login or linked on the
  # slips, else the name the slips agree on.
  def resolve_inat(inat, found)
    handle = inat[:login].downcase
    user = account_for(inat, found)
    if user && user_fits?(inat, user)
      return resolve_user(handle, user, found, also: [inat[:name]])
    end
    return resolve_name(inat, found) if found.names.any? || !user

    review(handle, found, inat_name_note(inat))
  end

  # An account with no name entered is the person when its login is
  # the handle.
  def user_fits?(inat, user)
    return user.login.casecmp?(inat[:login]) if user.name.blank?

    inat_name_fits?(inat[:name], user.name)
  end

  def account_for(inat, found)
    User.find_by(login: inat[:login]) ||
      (User.find_by(id: found.users.keys.first) if found.users.size == 1)
  end

  def resolve_user(handle, user, found, also: [])
    known = [user.login, user.name, user.unique_text_name, *also].
            compact_blank
    same, near, odd = sort_names(found.names.keys, known)
    if odd.any?
      return review(handle, found, "User #{user.id} (#{user.login}) is " \
                                   "the person; slips say #{odd.join(", ")}")
    end

    result(:user, user, login: handle, name: user.unique_text_name,
                        names: [same, near])
  end

  def resolve_name(inat, found)
    name = dominant_name(found.names) if found.names.any?
    problem = name_problem(inat, found, name)
    return review(inat[:login].downcase, found, problem) if problem

    resolve_target(inat[:login], fuller_name(inat[:name], name), found)
  end

  # iNat's name for the person when it spells out what the slips
  # abbreviate ("Nicole Engel" for "N. Engel").
  def fuller_name(inat_name, name)
    return name unless inat_name.present? && same?(inat_name, name)

    inat_name.length > name.length ? inat_name : name
  end

  def name_problem(inat, found, name)
    return "no name beside it" if found.names.empty?
    return "slips disagree on the name" unless name
    return inat_name_note(inat) unless inat_name_fits?(inat[:name], name)

    "iNat gives no name; one slip" if
      inat[:name].blank? && found.obs_ids.size < 2
  end

  def resolve_target(login, name, found)
    same, near, = sort_names(found.names.keys, [name])
    existing = Participant.find_by(inat_username: login) ||
               Participant.matching(name)
    if existing && other_handle?(existing, login)
      return review(login.downcase, found, conflict_note(existing))
    end

    result(existing ? :participant : :create, existing,
           login:, name: existing&.name || name, names: [same, near])
  end

  # [the same person, misreads of them, someone else].
  def sort_names(texts, known)
    same = texts.select { |text| known.any? { |k| same?(text, k) } }
    near = (texts - same).select { |text| known.any? { |k| near?(text, k) } }
    [same, near, texts - same - near]
  end

  # The name on most of the slips, among those writing one person, and
  # not in capitals when another way of writing it isn't.
  def dominant_name(names)
    best = group_names(names.keys).max_by { |list| slips(names, list) }
    return unless slips(names, best) >= DOMINANT * slips(names, names.keys)

    best.max_by { |text| [capitals?(text) ? 0 : 1, names[text].size] }
  end

  def capitals?(text) = text == text.upcase

  def slips(names, texts) = texts.sum { |text| names[text].size }

  def group_names(texts)
    texts.each_with_object([]) do |text, groups|
      group = groups.find { |list| list.any? { |other| near?(text, other) } }
      group ? group << text : groups << [text]
    end
  end

  def same?(one, two)
    KEY.key(one) == KEY.key(two) || KEY.same_person?(one, two)
  end

  def near?(one, two)
    same?(one, two) ||
      (KEY.similar?(one, two) && KEY.givens_compatible?(one, two))
  end

  # A blank name, the same person, or just their given name ("Giovanna").
  def inat_name_fits?(inat_name, name)
    return true if inat_name.blank?
    return true if same?(inat_name, name)

    words = KEY.words(inat_name)
    words.size == 1 && KEY.words(name).first.to_s.start_with?(words.first)
  end

  def other_handle?(participant, login)
    handle = participant.inat_handle
    handle.present? && !handle.casecmp?(login)
  end

  def inat_name_note(inat)
    "iNat calls #{inat[:login]} #{inat[:name].inspect}"
  end

  def conflict_note(participant)
    "#{participant.name} (Participant #{participant.id}) has iNat " \
      "handle #{participant.inat_handle}"
  end

  def missing_note(handle, found)
    near = known_handles.select do |other|
      other.downcase.levenshtein_distance_to(handle) <= NEAR_EDITS
    end
    near += User.where(id: found.users.keys).filter_map(&:inat_username)
    return "not on iNat" if near.empty?

    "not on iNat; perhaps #{near.uniq(&:downcase).join(" or ")}"
  end

  def known_handles
    @known_handles ||=
      (User.where.not(inat_username: [nil, ""]).pluck(:inat_username) +
       Participant.where.not(inat_username: [nil, ""]).pluck(:inat_username)).
      uniq(&:downcase)
  end

  # names: [spellings to keep, misreads to link but not keep].
  def result(action, target, login:, name:, names:)
    spellings = (names.first + [login]).uniq(&:downcase)
    Result.new(handle: login.downcase, action:, name:, login:, target:,
               spellings:, obs_ids: linkable(spellings + names.last),
               note: nil)
  end

  def review(handle, found, note)
    Result.new(handle:, action: :review, name: nil, login: nil, target: nil,
               spellings: [], obs_ids: found.obs_ids, note:)
  end

  # Observations with no collector link whose text is one of these, as
  # typed or by its letters.
  def linkable(texts)
    folded = texts.to_set { |text| fold(text) }
    keys = texts.map { |text| KEY.key(text) }.
           select { |key| key.size >= KEY::MIN_KEY }.to_set
    unlinked.filter_map do |text, ids|
      ids if folded.include?(fold(text)) || keys.include?(KEY.key(text))
    end.flatten
  end

  def unlinked = @unlinked ||= Participant.unlinked_collector_texts

  def fold(text) = I18n.transliterate(text.to_s).downcase.squish

  def participant_for(result)
    case result.action
    when :create
      Participant.create!(name: result.name, inat_username: result.login)
    when :user then Participant.for_user(result.target)
    when :participant then claim_handle(result.target, result.login)
    end
  end

  def claim_handle(participant, login)
    if participant.user_id.nil? && participant.inat_username.blank?
      participant.update!(inat_username: login)
    end
    participant
  end
end
