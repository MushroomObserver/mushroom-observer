# frozen_string_literal: true

class Inat
  # One alerting project's side of the cycle (#5416): the taxa it
  # watches, and whether a candidate observation belongs to it.
  #
  # The preview asks iNat the same question as a search -- taxa AND
  # places AND box AND dates (`Inat::ConstraintMapper`). This asks it
  # of one observation, locally, so the two agree about what belongs.
  # The difference is what the answer is for: a count there, a message
  # here.
  #
  # A project qualifies only with target names and target locations
  # set. Those are what make the poll selective, and they are what a
  # rare challenge has; a foray wants importing, not alerts.
  class AlertCriteria
    def self.all_alerting(site)
      ProjectExternalSite.where(external_site: site,
                                project: Project.alerting).
        includes(project: [:target_names, :target_locations, :location]).
        map { |row| new(row) }.select(&:qualified?)
    end

    attr_reader :project_site, :project

    def initialize(project_site)
      @project_site = project_site
      @project = project_site.project
    end

    def qualified?
      project.target_names_present? && project.target_locations_present? &&
        taxon_ids.any?
    end

    def taxon_ids
      @taxon_ids ||= target_taxa.keys
    end

    # The identification this project would be told about: a current
    # one naming a taxon it watches, or anything below one. The newest
    # wins when there are several, since that is what the observation
    # now says.
    def alertable_identification(candidate)
      candidate.current_identifications.
        select { |ident| target_taxon_id_for(ident) }.
        max_by { |ident| ident[:id].to_i }
    end

    # What to report on an observation this project has already been
    # told about: the newest current identification, whatever it
    # names. A name a project does not watch is the case the
    # coordinators asked to hear about -- a temporary code applied to
    # an observation it holds, which they confirm by hand -- and a new
    # observation still needs a watched name, which
    # `alertable_identification` answers. Only one made `since` the
    # project was last told: any edit brings an observation back into
    # the poll, and an older identification is not what changed.
    def activity_identification(candidate, since: nil)
      candidate.current_identifications.
        select { |ident| made_since?(ident, since) }.
        max_by { |ident| ident[:id].to_i }
    end

    # The watched name the identification matched, which is what the
    # message names. iNat's search includes a taxon's descendants, so
    # a project watching Amanita hears about Amanita muscaria under
    # the name it entered.
    def target_name_for(identification)
      target_taxa[target_taxon_id_for(identification)]
    end

    def matches?(candidate)
      within_dates?(candidate.observed_on) && within_area?(candidate)
    end

    # Whoever opted in, which is nobody until an admin subscribes.
    # Being an admin of a project is not a request to be told what
    # iNaturalist identified overnight.
    def recipients
      project.alert_recipients
    end

    private

    # An identification iNat gives no date for is taken as new.
    def made_since?(identification, since)
      made = identification[:created_at]
      since.nil? || made.nil? || made > since
    end

    def target_taxa
      @target_taxa ||= mapper.target_taxa
    end

    def mapper
      @mapper ||= Inat::ConstraintMapper.new(project)
    end

    # The watched taxon the identification sits at or under. The
    # deepest one when the project watches both a genus and one of its
    # species, since `ancestor_ids` runs from the kingdom down and the
    # species is the more particular answer.
    def target_taxon_id_for(identification)
      return identification[:taxon_id] if
        taxon_ids.include?(identification[:taxon_id])

      (identification[:ancestor_ids] & taxon_ids).last
    end

    def within_dates?(observed_on)
      return true if observed_on.blank?
      return false if project.start_date && observed_on < project.start_date
      return false if project.end_date && observed_on > project.end_date

      true
    end

    # An observation iNat gives no point for still belongs: it
    # withholds the point for a private observation, and a rare one
    # is the case where an admin most wants to hear. The preview
    # counts it too, for the same reason. An obscured observation
    # does carry a point and is matched on it.
    def within_area?(candidate)
      return true if candidate.lat.nil? || candidate.lng.nil?

      inside_project_box?(candidate) && inside_a_target_location?(candidate)
    end

    def inside_project_box?(candidate)
      box = project.location
      return true if box.nil?

      inside?(box, candidate)
    end

    def inside_a_target_location?(candidate)
      project.target_locations.any? { |loc| inside?(loc, candidate) }
    end

    def inside?(location, candidate)
      location.contains?(candidate.lat, candidate.lng)
    end
  end
end
