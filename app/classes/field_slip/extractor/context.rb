# frozen_string_literal: true

class FieldSlip
  module Extractor
    # What the prompt needs to know about the observation an image
    # belongs to: which project's aliases apply, what the event's dates
    # were, and which slip code is already attached (so the model's
    # reading of the printed code can be checked against it).
    #
    # An image can hang off several observations and an observation can
    # be in several projects; both are rare, and taking the first is
    # enough to build a prompt -- the reviewer sees every value before
    # anything is saved.
    class Context
      # `observation`: the Observation to build the prompt for. If the
      # scan is for an Observation (e.g., during an import), then that
      # Observation.  Otherwise just use the first associated observation.
      # `code`: a slip code from the photo's QR code. Before a slip is
      # attached, its prefix ("NEMF" in "NEMF-12836") tells which event,
      # and so which slip layout, the photo shows.
      def self.for_image(image, observation: nil, code: nil)
        new(observation: observation || image.observations.first, code:)
      end

      attr_reader :observation

      def initialize(observation:, code: nil)
        @observation = observation
        @code = code
      end

      # The attached slip's event is authoritative: an observation
      # can sit in several projects (the obs form pre-checks the last
      # one used), and picking `projects.first` read the wrong event's
      # aliases and template for a slip that says exactly which event
      # it belongs to -- including a spare slip, whose printed prefix
      # still names it (see FieldSlip#event_project).
      def project
        @project ||= slip_project || code_project ||
                     observation&.projects&.first
      end

      # Which printed layout this project's slips use.
      def template
        @template ||= FieldSlip::Template.for_project(project)
      end

      def field_slip_code
        observation&.field_slip&.code
      end

      # [name, target-name] pairs for the project's aliases of these types,
      # newest first so a corrected alias outranks a stale one when the
      # list is truncated.
      def aliases(target_types)
        return [] unless project

        ProjectAlias.where(project: project, target_type: target_types).
          includes(:target).order(updated_at: :desc).
          filter_map { |a| [a.name, alias_target_name(a)] if a.target }
      end

      def date_range
        return nil unless project&.start_date && project.end_date

        [project.start_date.to_s, project.end_date.to_s]
      end

      private

      def alias_target_name(project_alias)
        target = project_alias.target
        case target
        when Location, Participant then target.name
        when User then target.legal_name.presence || target.login
        else target.to_s
        end
      end

      def slip_project = observation&.field_slip&.event_project

      def code_project
        prefix = FieldSlip.prefix_for_code(@code)
        prefix && Project.find_by(field_slip_prefix: prefix)
      end
    end
  end
end
