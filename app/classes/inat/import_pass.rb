# frozen_string_literal: true

class Inat
  # The import half of the cycle (#5416, #5831): one pass over the
  # projects configured to bring iNaturalist observations in, run from
  # the ten-minute cycle ahead of the alert emails, so a message can
  # say an observation is already on MO.
  #
  # What a pass covers is the project's saved configuration, read
  # through `Inat::ProjectSearch` -- the same search the candidate
  # count and a project admin's manual import read, so the number an
  # admin is shown and what a cycle brings in answer one question.

  # Each project keeps one import record for its automatic imports,
  # separate from any a project admin starts by hand, handed to
  # `InatImportJob` as a continuation: no OAuth handshake, and the
  # service account's token.

  # One batch a project a cycle, resumed next cycle from the cursor the
  # batch leaves on the record, so a sweep spans cycles instead of
  # restarting in each one -- which is what keeps a candidate MO
  # declines from being re-read every ten minutes. Backfilling a
  # project is a manual import's job.

  # Oldest record first, so a project with a long backlog cannot hold
  # the others out of a cycle.
  class ImportPass
    # notes say why a pass brought nothing in, which a count of zero
    # cannot: no project asks for the cycle, or one was deferred. The
    # cycle logs them; they are the ordinary state of things, not
    # something to raise.
    attr_reader :warnings, :notes, :started, :imported

    def self.run(...) = new(...).run

    # `only` runs one project rather than every project asking for
    # the cycle, and `single_batch` false walks the whole search
    # instead of a batch a cycle -- what turning automatic
    # importing on starts with, so the number the modal quoted
    # arrives rather than trickling in over cycles (#5853).
    def initialize(site: ExternalSite.inaturalist, only: nil,
                   single_batch: true)
      @site = site
      @only = only
      @single_batch = single_batch
      @warnings = []
      @notes = []
      @started = 0
      @imported = 0
    end

    def run
      return no_sources if sources.empty?
      return refuse_without_importer unless importer

      credential = Inat::ServiceCredential.mint
      return refuse(credential) unless usable?(credential)

      @api_token = credential.api_token
      sources.each { |source| import_from(source) }
      self
    end

    private

    def no_sources
      @notes << "No project has automatic iNaturalist importing on."
      self
    end

    def sources
      @sources ||=
        scope.
        includes(project: [:target_names, :target_locations, :location]).
        sort_by { |source| record_for(source)&.updated_at || Time.zone.at(0) }
    end

    # Importing without writing the back-link would leave iNaturalist
    # with no sign MO holds the observation, and the candidate search
    # relies on that field to stop handing the same observation back,
    # so a pass that would write one and cannot imports nothing. Where
    # the link is not written at all -- development -- the credential is
    # for nothing, and the reads a batch makes are of public records, so
    # the pass runs unauthenticated.
    def usable?(credential)
      credential.usable? || !InatImport.writes_back_by_default?
    end

    # The records an unattended import creates are MO's doing, so they
    # belong to MO's importer account rather than to whoever happens to
    # own the project. That account also holds the one API key the
    # import presents to API2, instead of a key appearing in a
    # project owner's account for an import they did not run.
    def importer
      return @importer if defined?(@importer)

      @importer = User.find_by(login: Inat::Constants::IMPORTER_LOGIN)
    end

    def refuse_without_importer
      @warnings << :inat_no_importer_account.
                   l(login: Inat::Constants::IMPORTER_LOGIN)
      self
    end

    def refuse(credential)
      @warnings << credential.problem
      self
    end

    def import_from(source)
      search = Inat::ProjectSearch.new(source)
      return unless ready?(source, search)

      record = prepare(source, search)
      @started += 1
      InatImportJob.perform_now(record, id_above: record.walk_cursor,
                                        continuation: true,
                                        single_batch: @single_batch)
      @imported += record.reload.imported_count.to_i
      collect_errors(source, record)
    rescue StandardError => e
      @warnings << "Automatic iNat import for project #{source.project_id} " \
                   "failed: #{e.message}"
    end

    def ready?(source, search)
      return false if walking?(source)
      return false unless configured?(source)
      return false unless targets_checked?(source, search)
      return false unless targets_resolved?(source, search)

      under_the_cap?(source)
    end

    # Asked for before anything is pulled in, every run: the
    # number a project admin was shown when they turned this on
    # says nothing about what the search covers today. Past the
    # cap the run imports nothing and hands the switch back to
    # the project admin, who sees the panel saying so (#5853).
    # Asking stores the number, and a row storing one past the cap
    # drops the switch itself, so what is left to do here is say so.
    def under_the_cap?(source)
      total = Inat::CandidateCount.answer(project_site: source)
      return false unless answered?(source, total)
      return true if source.reload.auto_import?

      @warnings << "Automatic iNat import for project " \
                   "#{source.project_id} is off: #{total} " \
                   "waiting would carry it past " \
                   "#{Inat::Constants::IMPORT_CAP} imports."
      false
    end

    # The last stored number says nothing about what the search
    # covers today, so a pass iNaturalist gave no count holds.
    def answered?(source, total)
      return true if total

      @notes << "Project #{source.project_id} waits: iNaturalist " \
                "gave no count this pass."
      false
    end

    # The project's one automatic import record, still Importing: a
    # whole-search walk's continuation jobs hold it, and starting a
    # batch would reset its counters and walk from a cursor those
    # jobs have moved past. A walk that died is marked Done by
    # InatImportRecoveryJob, which frees the project again.
    def walking?(source)
      return false unless record_for(source)&.Importing?

      @notes << "Project #{source.project_id} waits on the automatic " \
                "import already running."
      true
    end

    def configured?(source)
      return true if source.configured?

      @warnings << "Project #{source.project_id} imports from " \
                   "iNaturalist with no source configured."
      false
    end

    # A target with no saved lookup would narrow the search to the
    # targets that do have one, which is a different import. The lookup
    # job runs daily anyway; this queues it and waits for the next
    # cycle.
    def targets_checked?(source, search)
      return true if search.complete?

      InatTargetLookupJob.perform_later(source.project)
      @notes << "Project #{source.project_id} waits on the target " \
                "lookups this pass asked for."
      false
    end

    # A project whose target names iNaturalist does not know would
    # import every fungus in its area and dates, which is the case the
    # manual import refuses too.
    def targets_resolved?(source, search)
      return true if search.targets_resolved?

      @warnings << "Automatic iNat import for project " \
                   "#{source.project_id} is held: iNaturalist knows " \
                   "none of #{search.unresolved_names.join(", ")}."
      false
    end

    # One record per project, reused by every pass, so its counters and
    # its log read as the history of that project's automatic imports.
    # Held against the project id, since a pass reads it twice: once to
    # order the sources, once to run one.
    def record_for(source)
      @records ||= {}
      return @records[source.project_id] if @records.key?(source.project_id)

      @records[source.project_id] =
        InatImport.find_by(project_id: source.project_id,
                           inat_username: nil, import_others: true)
    end

    def scope
      return ProjectExternalSite.where(id: @only.id) if @only

      ProjectExternalSite.auto_importing.where(external_site: @site)
    end

    def prepare(source, search)
      record = record_for(source) ||
               InatImport.new(project_id: source.project_id,
                              import_others: true)
      record.user = importer
      record.update!(fresh_pass_attributes(search))
      @records[source.project_id] = record
    end

    def fresh_pass_attributes(search)
      { state: "Importing", token: @api_token, inat_url: search.url,
        original_inat_url: nil, inat_ids: "", import_all: false,
        recheck_all: false, create_skeletons: true, imported_count: 0,
        ignored_not_importable_count: 0, ignored_date_missing_count: 0,
        ignored_already_imported_count: 0, ignored_unlicensed_count: 0,
        unlicensed_inat_ids: [], skeleton_imported_count: 0,
        response_errors: "", started_at: Time.zone.now, ended_at: nil,
        cancel: false }
    end

    # Whatever the import recorded against itself reaches #alerts once,
    # per project, rather than per observation.
    def collect_errors(source, record)
      errors = record.response_errors.to_s.strip
      return if errors.blank?

      @warnings << "Automatic iNat import for project " \
                   "#{source.project_id} reported: #{errors}"
    end
  end
end
