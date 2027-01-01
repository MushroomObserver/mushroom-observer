# frozen_string_literal: true

require("test_helper")

# Controller tests for nucleotide sequences
class SequencesControllerTest < FunctionalTestCase
  include QueryParamRoundTripTestHelpers

  # Sequences on a reflection are source-owned; native adds route to
  # the occurrence companion (#4214).
  def test_new_on_reflection_redirects_to_companion_form
    obs = observations(:imported_inat_obs)
    obs.update_column(:reflected_at, Time.zone.now)
    login(obs.user.login)

    get(:new, params: { observation_id: obs.id })

    companion = reflection_companion(obs)
    assert_not_nil(companion, "a companion should have been created")
    assert_not(companion.reflection?)
    assert_redirected_to(new_sequence_path(observation_id: companion.id))
    assert_flash_success(:sequence_on_reflection_companion_created)
  end

  def test_create_on_reflection_lands_sequence_on_companion
    obs = observations(:imported_inat_obs)
    obs.update_column(:reflected_at, Time.zone.now)
    login(obs.user.login)
    params = { observation_id: obs.id,
               sequence: { locus: "ITS", bases: ITS_BASES } }

    assert_difference("Sequence.count", 1) { post(:create, params: params) }

    companion = reflection_companion(obs)
    seq = Sequence.find_by(observation: companion, locus: "ITS")
    assert_not_nil(seq, "the sequence should land on the companion")
    assert_users_equal(obs.user, seq.user)
    assert_users_equal(obs.user, companion.user,
                       "the companion belongs to the actor, as in the " \
                       "Edit flow")
    assert_empty(obs.reload.sequences, "the reflection gains no sequence")
  end

  # Anyone may sequence the specimen (labs add sequences to other
  # people's collections): a non-editor's sequence lands on the
  # IMPORTER's companion; the sequence itself belongs to the adder.
  def test_create_on_reflection_by_non_editor_uses_importers_companion
    obs = observations(:imported_inat_obs)
    obs.update_column(:reflected_at, Time.zone.now)
    adder = users(:zero_user)
    login(adder.login)
    params = { observation_id: obs.id,
               sequence: { locus: "ITS", bases: ITS_BASES } }

    assert_difference("Sequence.count", 1) { post(:create, params: params) }

    companion = reflection_companion(obs)
    seq = Sequence.find_by(observation: companion, locus: "ITS")
    assert_not_nil(seq, "the sequence should land on the companion")
    assert_users_equal(adder, seq.user, "the adder owns their sequence")
    assert_users_equal(obs.user, companion.user,
                       "a non-editor's add creates the companion as " \
                       "the importer's")
    assert_empty(obs.reload.sequences, "the reflection gains no sequence")
  end

  def test_new_on_reflection_reuses_existing_companion
    obs = observations(:imported_inat_obs)
    obs.update_column(:reflected_at, Time.zone.now)
    companion = Observation::Companion.new(obs, obs.user).create
    login(obs.user.login)

    assert_no_difference("Observation.count") do
      get(:new, params: { observation_id: obs.id })
    end

    assert_redirected_to(new_sequence_path(observation_id: companion.id))
    assert_flash_success(:sequence_on_reflection_companion_existing)
  end

  def test_new_on_reflection_reports_companion_creation_failure
    obs = observations(:imported_inat_obs)
    obs.update_column(:reflected_at, Time.zone.now)
    login(obs.user.login)
    invalid = Observation.new
    invalid.errors.add(:base, :occurrence_max_observations_exceeded,
                       max: Occurrence::MAX_OBSERVATIONS)
    failing = Struct.new(:record) do
      def existing = nil

      def create
        raise(ActiveRecord::RecordInvalid.new(record))
      end
    end.new(invalid)

    Observation::Companion.stub(:new, ->(*) { failing }) do
      get(:new, params: { observation_id: obs.id })
    end

    assert_flash_error
    assert_redirected_to(permanent_observation_path(id: obs.id))
  end

  def reflection_companion(obs)
    occurrence = obs.reload.occurrence
    return nil unless occurrence

    occurrence.observations.where.not(id: obs.id).first
  end

  # See QueryParamRoundTripTestHelpers.
  def test_create_query_from_url_params_recognizes_every_top_level_param
    login

    assert_all_top_level_params_survive(
      Query::Sequences, :Sequence,
      overrides: {
        id_in_set: sequences(:local_sequence).id,
        by_users: rolf.id,
        observations: observations(:minimal_unknown_obs).id
      }
    )
  end

  ITS_BASES =
    "gagtatgtgc acacctgccg tctttatcta tccacctgtg cacacattgt agtcttgggg" \
    "gattggttag cgacaatttt tgttgccatg tcgtcctctg gggtctatgt tatcataaac" \
    "cacttagtat gtcgtagaat gaagtatttg ggcctcagtg cctataaaac aaaatacaac" \
    "tttcagcaac ggatctcttg gctctcgcat cgatgaagaa cgcagcgaaa tgcgataagt" \
    "aatgtgaatt gcagaattca gtgaatcatc gaatctttga acgcaccttg cgctccttgg" \
    "tattccgagg agcatgcctg tttgagtgtc attaaattct caacccctcc agcttttgtt" \
    "gctggtcgtg gcttggatat gggagtgttt gctggtctca ttcgagatca gctctcctga" \
    "aatacattag tggaaccgtt tgcgatccgt caccggtgtg ataattatct acgccataga" \
    "ctgtgaacgc tctctgtatt gttctgcttc taactgtctt attaaaggac aacaatattg" \
    "aacttttgac ctcaaatcag gtaggactac ccgctgaact taagcatatc aataa"

  def obs_creator(sequence)
    sequence.observation.user
  end

  def test_index
    login
    obs = observations(:genbanked_obs)
    query = Query.lookup_and_save(:Sequence, observations: obs)
    results = query.results
    assert_operator(results.count, :>, 3)
    q = @controller.q_param(query)

    get(:index, params: { q:, id: results[2].id })
    assert_response(:success)
  end

  def test_index_all
    login
    get(:index, params: { all: true })

    assert_response(:success)
    # assert_select("#title", { text: "#{:sequence.ti} Index" },
    #               "index should display #{:sequences.ti} Index")
    assert_select("body.sequences__index", true)
    Sequence.find_each do |sequence|
      assert_select(
        "a[href *= '#{sequence_path(sequence)}']", true,
        "Sequence Index missing link to #{sequence.format_name})"
      )
    end
  end

  def test_index_by_observation
    login

    by = "observation"
    get(:index, params: { by: })

    assert_response(:success)
    assert_page_title(:sequences.ti)
    assert_sorted_by(by)

    Sequence.find_each do |sequence|
      assert_select(
        "a[href *= '#{sequence_path(sequence)}']", true,
        "Sequence Index missing link to #{sequence.format_name})"
      )
    end
  end

  def test_show
    login
    # Prove sequence displayed if called with id of sequence in db
    sequence = sequences(:local_sequence)
    get(:show, params: { id: sequence.id })
    assert_response(:success)
    # `local_sequence` has bases, so the bases block gets a
    # copy-to-clipboard button next to its heading.
    assert_select("button[data-controller='clipboard']")
    assert_select("button[data-clipboard-text-value='#{sequence.bases}']")
    # BLAST links render unconditionally — both NCBI and MycoBLAST.
    assert_select("a[href='#{sequence.blast_url}']")
    assert_select("a[href='#{Sequence.mycoblast_url}']")
  end

  # Cover the deposit branch — `local_sequence` has no archive /
  # accession set so `render_deposit` doesn't run on test_show.
  def test_show_deposited_sequence
    login
    sequence = sequences(:deposited_sequence)
    get(:show, params: { id: sequence.id })
    assert_response(:success)
    assert_select("a[href*='ncbi.nlm.nih.gov']")
    # No bases on this sequence — no bases block, so no copy-bases
    # button. (The page still has an unrelated id-copy badge near
    # the title, hence scoping to the clipboard-text-value attr
    # rather than the generic clipboard controller.)
    assert_select("button[data-clipboard-text-value]", false)
  end

  def test_show_nonexistent_sequence
    # Prove index displayed if called with id of sequence not in db
    login
    get(:show, params: { id: 666 })
    assert_redirected_to(action: :index)
  end

  def test_show_next
    query = Query.lookup_and_save(:Sequence)
    assert_operator(query.num_results, :>, 1)
    number1 = query.results[0]
    number2 = query.results[1]
    q = @controller.q_param(query)

    login
    get(:show, params: { id: number1.id, q: q, flow: "next" })
    assert_redirected_to(sequence_path(number2, q: q))
  end

  def test_show_prev
    query = Query.lookup_and_save(:Sequence)
    assert_operator(query.num_results, :>, 1)
    number1 = query.results[0]
    number2 = query.results[1]
    q = @controller.q_param(query)

    login
    get(:show, params: { id: number2.id, q: q, flow: "prev" })
    assert_redirected_to(sequence_path(number1, q:))
  end

  def test_new
    # choose an obs not owned by Rolf (`requires_login` will login Rolf)
    obs = observations(:minimal_unknown_obs)
    params = { observation_id: obs.id }

    login("zero") # This user has no Observations
    get(:new, params:)

    assert_response(:success,
                    "A user should be able to get form to add Sequence " \
                    "to someone else's Observation")
    assert_select(
      "input[name='observation_id'][value='#{obs.id}']",
      true,
      "Sequence form is missing its hidden observation_id field"
    )
  end

  def test_new_turbo
    obs = observations(:minimal_unknown_obs)

    login("zero") # This user has no Observations
    get(:new, params: { observation_id: obs.id }, format: :turbo_stream)
    # Verify ModalForm + SequenceForm components rendered
    assert_select(".modal-form")
    assert_select("form#sequence_form")
    assert_select("textarea#sequence_locus")
    assert_select("textarea#sequence_bases")
    assert_select("select#sequence_archive")
    assert_select("input#sequence_accession")
  end

  def test_new_login_required
    # choose an obs not owned by Rolf (`requires_login` will login Rolf)
    obs = observations(:minimal_unknown_obs)
    params = { observation_id: obs.id }

    # Prove method requires login
    get(:new, params: params)
    assert_response(:redirect)
  end

  def test_create
    # Normal happy path
    # Prove logged-in user can add sequence to someone else's Observation
    obs = observations(:detailed_unknown_obs)
    locus = "ITS"
    bases = ITS_BASES
    params = {
      observation_id: obs.id,
      sequence: { locus: locus,
                  bases: bases }
    }
    user = users(:zero_user) # This user has no Observations

    login(user.login)

    assert_difference("Sequence.count", 1) { post(:create, params: params) }
    sequence = Sequence.last
    assert_objs_equal(obs, sequence.observation)
    assert_users_equal(user, sequence.user)
    assert_equal(locus, sequence.locus)
    assert_equal(bases, sequence.bases)
    assert_empty(sequence.archive)
    assert_empty(sequence.accession)
    assert_redirected_to(obs.show_link_args)
    assert_flash_success
    assert(obs.rss_log.notes.include?("log_sequence_added"),
           "Failed to include Sequence added in RssLog for Observation")
  end

  def test_turbo_create
    params = {
      observation_id: observations(:detailed_unknown_obs).id,
      sequence: { locus: "ITS",
                  bases: ITS_BASES }
    }
    login
    assert_difference("Sequence.count", 1) do
      post(:create, params: params,
                    format: :turbo_stream)
    end
  end

  def test_create_non_repo_sequence
    # Prove user can create non-repository Sequence
    obs = observations(:detailed_unknown_obs)
    owner = obs.user
    locus = "ITS"
    bases = "gagtatgtgc acacctgccg tctttatcta tccacctgtg cacacattgt agtcttgggg"
    params = {
      observation_id: obs.id,
      sequence: { locus: locus,
                  bases: bases }
    }
    login(owner.login)

    assert_difference("Sequence.count", 1) { post(:create, params: params) }
    sequence = Sequence.last
    assert_objs_equal(obs, sequence.observation)
    assert_users_equal(owner, sequence.user)
    assert_equal(locus, sequence.locus)
    assert_equal(bases, sequence.bases)
    assert_empty(sequence.archive)
    assert_empty(sequence.accession)
    assert_redirected_to(obs.show_link_args)
    assert_flash_success
    assert(obs.rss_log.notes.include?("log_sequence_added"),
           "Failed to include Sequence added in RssLog for Observation")
  end

  def test_create_repo_sequence
    # Prove admin can create repository Sequence
    obs = observations(:detailed_unknown_obs)
    locus =     "ITS"
    archive =   "GenBank"
    accession = "KY366491.1"
    params = {
      observation_id: obs.id,
      sequence: { locus: locus,
                  archive: archive,
                  accession: accession }
    }
    make_admin("zero")

    assert_difference("Sequence.count", 1) { post(:create, params: params) }
    sequence = Sequence.last
    assert_equal(locus, sequence.locus)
    assert_empty(sequence.bases)
    assert_equal(archive, sequence.archive)
    assert_equal(accession, sequence.accession)
    assert_redirected_to(obs.show_link_args)
  end

  def test_create_no_login
    # Prove user must be logged in to create Sequence
    obs = observations(:detailed_unknown_obs)
    locus = "ITS"
    bases = ITS_BASES
    params = {
      observation_id: obs.id,
      sequence: { locus: locus,
                  bases: bases }
    }

    assert_no_difference("Sequence.count") { post(:create, params: params) }
  end

  def test_create_no_locus
    # Prove that locus is required.
    obs = observations(:coprinus_comatus_obs)
    params = { observation_id: obs.id,
               sequence: { locus: "",
                           bases: "actgct" } }
    login(obs.user.login)

    assert_no_difference("Sequence.count") { post(:create, params: params) }
    assert_unprocessable # form re-render is a same-fetch Turbo Drive response
    assert_flash_error
    assert_select("form[data-turbo='true']")
  end

  def test_create_no_bases_or_equivalent
    # Prove that bases or archive+accession required.
    obs = observations(:coprinus_comatus_obs)
    params = { observation_id: obs.id,
               sequence: { locus: "ITS" } }
    login(obs.user.login)

    assert_no_difference("Sequence.count") { post(:create, params: params) }
    assert_unprocessable # form re-render is a same-fetch Turbo Drive response
    assert_flash_error
  end

  def test_create_archive_without_accession
    # Prove that accession required if archive present.
    obs = observations(:coprinus_comatus_obs)
    params = { observation_id: obs.id,
               sequence: { locus: "ITS", archive: "GenBank" } }
    login(obs.user.login)

    assert_no_difference("Sequence.count") { post(:create, params: params) }
    assert_unprocessable # form re-render is a same-fetch Turbo Drive response
    assert_flash_error
  end

  def test_create_accession_without_archive
    obs = observations(:coprinus_comatus_obs)
    params = { observation_id: obs.id,
               sequence: { locus: "ITS", accession: "KY133294.1" } }
    login(obs.user.login)

    assert_no_difference("Sequence.count") { post(:create, params: params) }
    assert_unprocessable # form re-render is a same-fetch Turbo Drive response
    assert_flash_error
  end

  def test_create_redirect
    obs = observations(:genbanked_obs)
    @controller.find_or_create_query(:Sequence, observations: obs)
    params = { observation_id: obs.id,
               sequence: { locus: "ITS", bases: "atgc" } }

    login(obs.user.login)

    # Prove that post keeps query params intact.
    post(:create, params: params)
    assert_redirected_to(obs.show_link_args,
                         "User should go to last query after creating Sequence")
    assert_session_query_record_is_correct
  end

  # See https://github.com/MushroomObserver/mushroom-observer/issues/1808
  def test_create_notes_with_caron
    obs = observations(:detailed_unknown_obs)
    locus = "ITS"
    bases = ITS_BASES
    caron = "ň"
    params = {
      observation_id: obs.id,
      sequence: { locus: locus,
                  bases: bases,
                  notes: caron }
    }

    login
    post(:create, params: params)

    assert_flash_success
    assert_equal(caron, Sequence.last.notes,
                 "Failed to include utf8 caron (#{caron}) in Sequence Notes")
  end

  def test_edit
    sequence = sequences(:local_sequence)
    obs      = sequence.observation
    observer = obs.user

    # Prove Observation's creator can edit Sequence
    login(observer.login)
    get(:edit, params: { id: sequence.id })
    assert_response(:success)
  end

  def test_edit_turbo
    sequence = sequences(:local_sequence)
    obs      = sequence.observation
    observer = obs.user

    # Prove Observation's creator can edit Sequence
    login(observer.login)
    get(:edit, params: { id: sequence.id }, format: :turbo_stream)
    # Verify ModalForm + SequenceForm components rendered
    assert_select(".modal-form")
    assert_select("form#sequence_form")
    assert_select("textarea#sequence_locus")
    assert_select("textarea#sequence_bases")
    assert_select("select#sequence_archive")
    assert_select("input#sequence_accession")
  end

  def test_edit_deposited_sequence
    sequence = sequences(:deposited_sequence)
    obs      = sequence.observation
    observer = obs.user

    # Prove Observation's creator can edit Sequence
    login(observer.login)
    get(:edit, params: { id: sequence.id })

    assert_response(:success)
    assert_select("select#sequence_archive", true,
                  "Edit form is missing the selected Archive") do
      assert_select("option[selected]", text: sequence.archive)
    end
  end

  def test_edit_by_admin
    sequence = sequences(:local_sequence)

    # Prove admin can edit Sequence of any Obs
    make_admin("zero")
    get(:edit, params: { id: sequence.id })
    assert_response(:success)
  end

  def test_edit_login_required
    sequence = sequences(:local_sequence)
    obs      = sequence.observation
    observer = obs.user
    assert_not_equal(rolf, observer)
    assert_not_equal(rolf, sequence.user)

    # Prove method requires login
    requires_login(:edit, id: sequence.id)
  end

  def test_edit_by_other_user
    sequence = sequences(:local_sequence)
    obs      = sequence.observation
    login("zero")

    # Prove user cannot edit Sequence he didn't create for Obs he didn't create
    get(:edit, params: { id: sequence.id })
    assert_redirected_to(obs.show_link_args)

    # Test turbo shows flash warning
    get(:edit, params: { id: sequence.id }, format: :turbo_stream)
    assert_flash_warning
    assert_select("turbo-stream[action='update'][target$='_flash']")
  end

  def test_edit_redirect
    obs      = observations(:genbanked_obs)
    sequence = obs.sequences[2]
    assert_operator(obs.sequences.count, :>, 3)
    @controller.find_or_create_query(:Sequence, observations: obs)
    params = { id: sequence.id,
               sequence: { locus: sequence.locus,
                           bases: sequence.bases,
                           archive: sequence.archive,
                           accession: sequence.accession } }

    # Prove that GET passes "back" and query param through to form.
    login(obs.user.login)
    get(:edit, params: params.merge(back: obs.id))

    assert_select("form:match('action', ?)",
                  %r{^/sequences/#{sequence.id}}, true,
                  "submit action for edit Sequence form should start with " \
                  "`/sequences/<sequence.id>`")
    assert_select("form:match('action', ?)", /back=#{obs.id}/, true,
                  "submit action for edit Sequence form should include " \
                  "param to go back to Observation (back=#{obs.id})")
    assert_session_query_record_is_correct
  end

  def test_update
    sequence = sequences(:local_sequence)
    obs = sequence.observation
    observer  = obs.user
    sequencer = sequence.user

    new_locus = "new locus"
    new_bases = ITS_BASES
    new_archive = "GenBank"
    new_accession = "KT968655"
    new_notes = "New notes."
    params = { id: sequence.id,
               sequence: { locus: new_locus,
                           bases: new_bases,
                           archive: new_archive,
                           accession: new_accession,
                           notes: new_notes } }

    # Prove Observation owner creator can edit Sequence
    login(observer.login)
    patch(:update, params: params)

    assert_redirected_to(obs.show_link_args)
    assert_flash_success

    assert_objs_equal(obs, sequence.observation)
    assert_users_equal(sequencer, sequence.user)

    sequence.reload
    assert_equal(new_locus, sequence.locus)
    assert_equal(new_bases, sequence.bases)
    assert_equal(new_archive, sequence.archive)
    assert_equal(new_accession, sequence.accession)
    assert_equal(new_notes, sequence.notes)

    obs.rss_log.reload
    assert(obs.rss_log.notes.include?("log_sequence"),
           "Failed to include Sequence change in RssLog for Observation")
  end

  # Exercises the turbo_stream branch of `update` so
  # `render_sequences_section_update` (panel re-render) is covered
  # at the controller layer, not just the system test.
  def test_update_sequence_turbo
    sequence = sequences(:local_sequence)
    obs = sequence.observation
    login(obs.user.login)
    params = {
      id: sequence.id,
      back: obs.id.to_s,
      sequence: {
        locus: sequence.locus,
        bases: sequence.bases,
        archive: sequence.archive,
        accession: sequence.accession,
        notes: "Updated notes via turbo"
      }
    }

    patch(:update, params: params, format: :turbo_stream)

    assert_response(:success)
    assert_equal("Updated notes via turbo", sequence.reload.notes)
    assert_select("turbo-stream[target='observation_sequences']")
  end

  def test_update_by_admin
    sequence = sequences(:local_sequence)
    obs = sequence.observation
    new_bases = ITS_BASES
    new_archive   = "GenBank"
    new_accession = "KT968655"
    params = { id: sequence.id,
               sequence: { locus: sequence.locus,
                           bases: new_bases,
                           archive: new_archive,
                           accession: new_accession,
                           notes: sequence.notes } }
    # Prove admin modify
    make_admin("zero")
    patch(:update, params: params)

    sequence.reload
    assert_equal(new_bases, sequence.reload.bases)
    assert_equal(new_archive, sequence.archive)
    assert_equal(new_accession, sequence.accession)
    obs.rss_log.reload
    assert(obs.rss_log.notes.include?("log_sequence_accessioned"),
           "Failed to include Sequence accessioned in RssLog for Observation")
  end

  def test_update_locus_by_observation_creator
    sequence = sequences(:local_sequence)
    new_locus = "new_locus"
    params = { id: sequence.id,
               sequence: { locus: new_locus,
                           bases: sequence.bases,
                           archive: sequence.archive,
                           accession: sequence.accession,
                           notes: sequence.notes } }
    # Prove Observation owner user can edit locus
    login(obs_creator(sequence).login)
    patch(:update, params: params)
    assert_equal(new_locus, sequence.reload.locus)
  end

  def test_update_not_logged_in
    sequence = sequences(:local_sequence)
    locus = "mtSSU"
    bases = ITS_BASES
    params = {
      id: sequence.id,
      sequence: { locus: locus,
                  bases: bases }
    }

    # Prove user must be logged in to edit Sequence.
    patch(:update, params: params)
    assert_not_equal(locus, sequence.reload.locus)
  end

  def test_update_not_observation_creator
    sequence = sequences(:local_sequence)
    changed_notes = "Changed notes"
    params = { id: sequence.id,
               sequence: { locus: sequence.locus,
                           bases: sequence.bases,
                           archive: sequence.bases,
                           accession: sequence.accession,
                           notes: changed_notes } }
    # Prove user must have created Observation to edit Sequence.
    login("zero")
    patch(:update, params: params)

    assert_not_equal(changed_notes, sequence.reload.notes)
    assert_flash(:permission_denied)
  end

  def test_update_no_locus
    sequence = sequences(:local_sequence)
    params = { id: sequence.id,
               sequence: { locus: "",
                           bases: sequence.bases,
                           archive: sequence.archive,
                           accession: sequence.accession,
                           notes: sequence.notes } }
    # Prove locus required.
    login(obs_creator(sequence).login)
    patch(:update, params: params)
    assert_unprocessable # form re-render is a same-fetch Turbo Drive response
    assert_flash_error
    assert_select("form[data-turbo='true']")
  end

  def test_update_no_bases_or_equivalent
    sequence = sequences(:local_sequence)
    params = { id: sequence.id,
               sequence: { locus: sequence.locus,
                           bases: "",
                           archive: "",
                           accession: "",
                           notes: sequence.notes } }
    # Prove bases or (archive and accession) required
    login(obs_creator(sequence).login)
    patch(:update, params: params)
    assert_unprocessable # form re-render is a same-fetch Turbo Drive response
    assert_flash_error
  end

  def test_update_archive_without_accession
    sequence = sequences(:local_sequence)
    params = { id: sequence.id,
               sequence: { locus: sequence.locus,
                           bases: sequence.bases,
                           archive: "Genbank",
                           accession: sequence.accession,
                           notes: sequence.notes } }
    # Prove accession is required if archive present.
    login(obs_creator(sequence).login)
    patch(:update, params: params)
    assert_unprocessable # form re-render is a same-fetch Turbo Drive response
    assert_flash_error
  end

  def test_update_accession_without_archive
    sequence = sequences(:local_sequence)
    params = { id: sequence.id,
               sequence: { locus: sequence.locus,
                           bases: sequence.bases,
                           archive: "",
                           accession: "KT968605",
                           notes: sequence.notes } }
    # Prove archive is required if accession present.
    login(obs_creator(sequence).login)
    patch(:update, params: params)
    assert_unprocessable # form re-render is a same-fetch Turbo Drive response
    assert_flash_error
  end

  def test_update_redirect
    obs = observations(:genbanked_obs)
    assert_operator(obs.sequences.count, :>, 3)
    sequence = obs.sequences[2]
    params = { id: sequence.id,
               sequence: { locus: sequence.locus,
                           bases: sequence.bases,
                           archive: sequence.archive,
                           accession: sequence.accession } }
    # Prove by default POST goes back to observation.
    login(obs.user.login)
    patch(:update, params: params)
    assert_redirected_to(obs.show_link_args)
  end

  def test_update_redirect_to_observation_keeps_params
    obs = observations(:genbanked_obs)
    assert_operator(obs.sequences.count, :>, 3)
    sequence = obs.sequences[2]
    @controller.find_or_create_query(:Sequence, observations: obs)
    params = { id: sequence.id,
               sequence: { locus: sequence.locus,
                           bases: sequence.bases,
                           archive: sequence.archive,
                           accession: sequence.accession } }
    # Prove that POST keeps query param when returning to observation.
    login(obs.user.login)
    patch(:update, params: params)
    assert_redirected_to(obs.show_link_args)
    assert_session_query_record_is_correct
  end

  def test_update_redirect_to_sequence_keeps_params
    obs = observations(:genbanked_obs)
    assert_operator(obs.sequences.count, :>, 3)
    sequence = obs.sequences[2]
    @controller.find_or_create_query(:Sequence, observations: obs)
    params = { id: sequence.id,
               sequence: { locus: sequence.locus,
                           bases: sequence.bases,
                           archive: sequence.archive,
                           accession: sequence.accession } }

    # Prove that POST keeps query param when returning to sequence.
    login(obs.user.login)
    patch(:update, params: params.merge(back: "show"))
    assert_redirected_to(sequence.show_link_args)
    assert_session_query_record_is_correct
  end

  def test_destroy
    sequence = sequences(:local_sequence)
    obs      = sequence.observation
    observer = obs.user

    # Prove Observation owner can destroy Sequence
    login(observer.login)

    assert_difference("Sequence.count", -1) do
      delete(:destroy, params: { id: sequence.id })
    end
    assert_redirected_to(obs.show_link_args)
    assert_flash_success
    assert(obs.rss_log.notes.include?("log_sequence_destroy"),
           "Failed to include Sequence destroyed in RssLog for Observation")
  end

  def test_destroy_no_login
    sequence = sequences(:local_sequence)

    # Prove user must be logged in to destroy Sequence.
    assert_no_difference("Sequence.count") do
      delete(:destroy, params: { id: sequence.id })
    end
  end

  def test_destroy_by_other_user
    sequence = sequences(:local_sequence)
    obs      = sequence.observation

    # Prove user cannot destroy Sequence he didn't create for Obs he doesn't own
    login("zero")
    assert_no_difference("Sequence.count") do
      delete(:destroy, params: { id: sequence.id })
    end
    assert_redirected_to(obs.show_link_args)
    assert_flash(:permission_denied)
  end

  def test_destroy_admin
    sequence = sequences(:local_sequence)
    obs      = sequence.observation

    # Prove admin can destroy Sequence
    make_admin("zero")
    assert_difference("Sequence.count", -1) do
      delete(:destroy, params: { id: sequence.id })
    end
    assert_redirected_to(obs.show_link_args)
    assert_flash_success
    assert(obs.rss_log.notes.include?("log_sequence_destroy"),
           "Failed to include Sequence destroyed in RssLog for Observation")
  end

  def test_destroy_redirect
    obs   = observations(:genbanked_obs)
    seqs  = obs.sequences

    # Prove by default it goes back to observation.
    login(obs.user.login)
    delete(:destroy, params: { id: seqs[0].id })
    assert_redirected_to(obs.show_link_args)
  end

  def test_destroy_redirect_to_observation_with_query
    obs   = observations(:genbanked_obs)
    seqs  = obs.sequences
    @controller.find_or_create_query(:Sequence, observations: obs)

    # Prove that it keeps track of query when returning to observation.
    login(obs.user.login)
    delete(:destroy, params: { id: seqs[1].id })
    assert_redirected_to(obs.show_link_args)
    assert_session_query_record_is_correct
  end

  # NOTE: No test for back: "index" because there's no destroy button on
  # sequences index. Destroy is only available on sequences#show and obs#show.

  # Bug: Destroy button on show page uses turbo_stream format, causing error
  # because we're not on an observation page. Should redirect instead.
  def test_destroy_turbo_from_show_page
    sequence = sequences(:local_sequence)
    sequence_count = Sequence.count

    login(sequence.user.login)
    # Simulate clicking Destroy button on the show page (back: "show")
    # The button incorrectly requests turbo_stream format
    delete(:destroy, params: { id: sequence.id, back: "show" },
                     format: :turbo_stream)

    # Should still successfully destroy and redirect (not error)
    assert_equal(sequence_count - 1, Sequence.count)
    # Should redirect to observation since we can't do turbo_stream update
    # on a non-observation page
    assert_redirected_to(sequence.observation.show_link_args)
  end

  # Destroy from observation page should redirect to observation
  def test_destroy_redirect_to_observation
    sequence = sequences(:local_sequence)
    observation = sequence.observation
    sequence_count = Sequence.count

    login(sequence.user.login)
    delete(:destroy, params: { id: sequence.id }, format: :turbo_stream)

    # Should successfully destroy and redirect to observation
    assert_equal(sequence_count - 1, Sequence.count)
    assert_redirected_to(observation.show_link_args)
  end

  # Test permission denied via turbo_stream from observation page
  def test_destroy_permission_denied_turbo_from_observation
    sequence = sequences(:local_sequence)
    sequence_count = Sequence.count

    # Login as different user who doesn't own the sequence
    login("mary")

    delete(:destroy, params: { id: sequence.id }, format: :turbo_stream)

    # Should not destroy and should render turbo_stream with flash
    assert_equal(sequence_count, Sequence.count)
    assert_response(:success)
    assert_select("turbo-stream[action=?][target=?]",
                  "replace", "observation_sequences")
  end

  # Test permission denied via turbo_stream from show page
  def test_destroy_permission_denied_turbo_from_show
    sequence = sequences(:local_sequence)
    sequence_count = Sequence.count

    login("mary")

    delete(:destroy,
           params: { id: sequence.id, back: "show" },
           format: :turbo_stream)

    # Should not destroy and should redirect to observation
    assert_equal(sequence_count, Sequence.count)
    assert_redirected_to(sequence.observation.show_link_args)
  end

  # An observer can remove a sequence another user put on their
  # Observation (a contaminant, say), and the log names the observer.
  def test_observation_owner_destroys_other_users_sequence
    sequence = sequence_by_other_user
    obs = sequence.observation
    login(obs.user.login)

    assert_difference("Sequence.count", -1) do
      delete(:destroy, params: { id: sequence.id })
    end
    assert_redirected_to(obs.show_link_args)
    assert_flash_success
    tag, args, = obs.rss_log.reload.parse_log.first
    assert_equal(:log_sequence_destroyed, tag)
    assert_equal(obs.user.login, args[:user])
  end

  def test_observation_owner_cannot_edit_other_users_sequence
    sequence = sequence_by_other_user
    obs = sequence.observation
    login(obs.user.login)

    get(:edit, params: { id: sequence.id })
    assert_redirected_to(obs.show_link_args)
    assert_flash(:permission_denied)
  end

  def test_observation_owner_cannot_update_other_users_sequence
    sequence = sequence_by_other_user
    login(sequence.observation.user.login)

    patch(:update, params: { id: sequence.id,
                             sequence: { locus: "LSU",
                                         bases: sequence.bases } })
    assert_equal("ITS", sequence.reload.locus)
    assert_flash(:permission_denied)
  end

  def test_third_party_cannot_destroy_sequence_on_others_observation
    sequence = sequence_by_other_user
    login("mary")

    assert_no_difference("Sequence.count") do
      delete(:destroy, params: { id: sequence.id })
    end
    assert_flash(:permission_denied)
  end

  private

  # A sequence rolf added to dick's Observation.
  def sequence_by_other_user
    Sequence.create!(observation: observations(:locally_sequenced_obs),
                     user: users(:rolf), locus: "ITS",
                     bases: "ACGTTGCAACGTTGCA")
  end
end
