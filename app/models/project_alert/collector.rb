# frozen_string_literal: true

class ProjectAlert
  # One set of digests per completed action (#5721).
  #
  # A person adding an observation, naming it and commenting on it
  # does one thing, so the projects watching for it hear once. Each
  # model callback hands the observation here instead of mailing, and
  # the request's end decides who hears what: ApplicationController
  # wraps every action, the API included.
  #
  # A record created outside a request raises nothing, which is what
  # an import and a resync want. A job that means to alert wraps its
  # perform in `around`.
  #
  # Nested blocks belong to the outer action, so a job that wraps its
  # work and a model that wraps a save do not each flush.
  #
  # An action that raises flushes nothing. The records it was about
  # rolled back with it.
  class Collector
    KEY = :project_alert_collector

    # The record whose arrival is worth naming as the reason, when an
    # action brings several: a comment is what someone wrote, a naming
    # is what they proposed, and the observation is the fallback.
    TARGET_RANK = { "Comment" => 0, "Naming" => 1, "Observation" => 2 }.freeze

    def self.current
      Thread.current[KEY]
    end

    # Collects whatever the block raises, then writes the rows and
    # mails them. Returns whatever the block returns.
    #
    # `mail: false` writes the rows and tells nobody, which is what an
    # import wants: whoever ran it knows what they brought in, and
    # iNaturalist told a watching project there. The rows still have
    # to exist, since a watched name arriving is what a later move off
    # it reads as activity on.
    def self.around(mail: true)
      return yield if current

      Thread.current[KEY] = new
      begin
        result = yield
        mail ? current.deliver : current.record_all
        current.add_to_automatic_projects
        result
      ensure
        Thread.current[KEY] = nil
      end
    end

    # Outside an action -- a console, a test, a callback MO does not
    # wrap -- there is nobody to flush, so the change raises nothing.
    def self.touch(observation, target, provisional: false, created: false)
      return if ProjectAlert.suppressed?

      current&.touch(observation, target, provisional:, created:)
    end

    # What else changed on an observation: data fields and location
    # (`ProjectAlert::Edits`). Reported only to a project that already
    # knows the observation, as activity on it.
    def self.touch_edits(observation, edits)
      return if edits.blank? || ProjectAlert.suppressed?

      current&.touch_edits(observation, edits)
    end

    # An edit can move an Observation into what a project matches,
    # which for a project adding automatically is the same arrival as
    # a new Observation. It says nothing to the digests, which speak
    # for what someone did rather than for what a record now reads
    # (#5853).
    def self.consider_for_adding(observation)
      return if ProjectAlert.suppressed?

      current&.consider_for_adding(observation)
    end

    def initialize
      @touched = {}
      @considered = {}
      @namings = Hash.new { |hash, key| hash[key] = [] }
      @provisional = {}
      @edits = Hash.new { |hash, key| hash[key] = [] }
      @created = Set.new
    end

    # `provisional` says the name arriving is a code waiting to be
    # confirmed, which only the resync knows: the flag lives on
    # iNaturalist, not on the MO Name.
    def touch(observation, target, provisional: false, created: false)
      return unless observation

      @namings[observation.id] << target if target.is_a?(Naming)
      @created << observation.id if created
      @provisional[observation.id] ||= provisional
      @touched[observation.id] = [observation, better_target(observation,
                                                             target)]
    end

    # For the adding half of the flush only: see
    # `self.consider_for_adding`.
    def consider_for_adding(observation)
      return unless observation

      @considered[observation.id] = observation
    end

    # An observation touched only by edits has no target: no record
    # arrived to name as the reason.
    def touch_edits(observation, edits)
      return unless observation

      @edits[observation.id] |= edits
      @touched[observation.id] ||= [observation, nil]
    end

    # The rows this action calls for, written.
    def record_all
      @touched.values.flat_map { |obs, target| record(obs, target) }
    end

    def deliver
      ProjectAlert.deliver_digests(record_all)
    end

    # A project that takes in what matches it without being asked
    # does that here, so an Observation joins as soon as the
    # action that made it finishes (#5853). Only arrivals count: a
    # Comment or Naming on an older Observation is activity for the
    # digests, not a reason to take it in.
    def add_to_automatic_projects
      Project::AutoAdder.add(@considered.values)
    end

    private

    # An observation is often saved again in the action that creates
    # it, filling in what the first save left out. None of that is an
    # edit to anything a project knew.
    def edits_for(observation)
      return [] if @created.include?(observation.id)

      @edits[observation.id]
    end

    # Keeps the most particular target an action offers.
    def better_target(observation, target)
      held = @touched[observation.id]&.last
      return target unless held && target

      [held, target].min_by { |record| TARGET_RANK[record.class.name] || 9 }
    end

    def record(observation, target)
      alerting_projects.filter_map do |project|
        alert_for(project, observation, target)
      end
    end

    # One query for the whole flush, and the Project instances it
    # returns hold what they expand: Project#expanded_target_name_id_set
    # memoizes per instance, and excluded_observations loads once per
    # instance. Querying inside the per-observation loop threw both
    # away, so an import paid for them again for every observation it
    # brought in.
    def alerting_projects
      @alerting_projects ||=
        Project.alerting.includes(:project_target_names,
                                  :project_target_locations).to_a
    end

    # What this project hears about an action on this observation. A
    # watched name arriving is new the first time and activity after
    # that; a comment is activity on an observation the project already
    # has. Anything else is somebody else's observation.
    def alert_for(project, observation, target)
      return nil if left_out?(project, observation)

      told = ProjectAlert.last_alert_for(project, observation)
      return activity_only(project, observation, target, told) if
        target.nil? || target.is_a?(Comment)

      name_alert(project, observation, target, told)
    end

    # Excluding an observation is how a project says it reviewed one and
    # left it out, so it hears no more about it. An iNaturalist
    # observation nobody imported has no row to exclude: the way to
    # leave one out is to import it and exclude it here.
    def left_out?(project, observation)
      project.excluded_observations.include?(observation)
    end

    # A watched name arriving, whether on a new observation or proposed
    # on an older one. A name arriving on an observation the project has
    # been told about is activity on it, whatever the name says.
    def name_alert(project, observation, target, told)
      name = watched_name(project, observation)
      return activity(project, observation, target, told.target_name) if
        name.nil? && told
      return nil unless name

      ProjectAlert.record_local(project: project, observation: observation,
                                target: target, target_name: name.text_name,
                                proposal: { name: name.text_name,
                                            edits: edits_for(observation) })
    end

    # A comment or an edit is nothing new: an observation becomes the
    # project's business by being added to it or reported to it, not by
    # being talked about or tidied up.
    def activity_only(project, observation, target, told)
      return activity(project, observation, target, told.target_name) if told
      return nil unless project.observations.exists?(observation.id)

      activity(project, observation, target,
               watched_name(project, observation)&.text_name.presence ||
               observation.name&.text_name.to_s)
    end

    def activity(project, observation, target, target_name)
      ProjectAlert.record_local(
        project: project, observation: observation, target: target,
        target_name: target_name,
        proposal: { name: observation.name&.text_name.to_s,
                    provisional: @provisional[observation.id] || false,
                    edits: edits_for(observation) }
      )
    end

    # The name this project watches that the observation now carries,
    # or that somebody proposed on it in this action.
    def watched_name(project, observation)
      return nil unless project.alert_matches_place?(observation)

      candidate_names(observation).find do |name|
        project.alert_matches_name?(name)
      end
    end

    def candidate_names(observation)
      [observation.name,
       *@namings[observation.id].map(&:name)].compact.uniq
    end
  end
end
