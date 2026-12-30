# frozen_string_literal: true

# Resolves project aliases typed into the observation form.
#
# A project alias is a short local name — "Barn", "Site 3" — that a
# project maps to a real Location or User. The field slip form resolved
# these on save; the observation form has to as well, now that a scanned
# slip lands there (#4932).
#
# Timing is not incidental. This runs *before* `validate_place_name`,
# because an alias is by design not a plausible place name, so
# `Location.dubious_reasons_for` would fail the save before the alias
# ever resolved. It also runs before `create_location_object_if_new`,
# which would otherwise offer to create a Location literally named
# "Barn".
#
# It overwrites `location_id` rather than reading it: the permitted-args
# list applies `location_id` *after* `place_name`, so a stale id beats
# the typed text. The autocompleter clears that id client-side when the
# text changes, but the form still supports `was_js_on`, so it has to be
# beaten server-side too.
module ObservationsController::ProjectAliases
  private

  def resolve_project_aliases
    resolve_alias_place_name
    resolve_alias_collector
    resolve_field_slip_notes
  end

  # The two field-slip note fields that aren't plain text. Both are stored
  # in the shape `FieldSlipNotesBuilder` writes from the slip form, so an
  # observation reads back the same whichever form entered it.
  def resolve_field_slip_notes
    return if @observation.notes.blank?

    resolve_id_by_note
    resolve_other_codes_note
  end

  # "Id by" stores a textile user name (or a Participant's name), resolved
  # through project aliases and then a unique-name lookup. Unmatched text
  # is kept verbatim — the person who identified a collection is not
  # always an MO user.
  def resolve_id_by_note
    typed = @observation.notes[:Field_Slip_ID_By].to_s.strip
    return if typed.blank?

    text = Observation.id_by_text(alias_person(typed) ||
                                  User.lookup_unique_text_name(typed))
    @observation.notes[:Field_Slip_ID_By] = text if text
  end

  # "Other Codes" becomes a link to iNaturalist when flagged as an iNat
  # id, and goes back to the bare code when the flag is cleared.
  #
  # Three states, not two. The checkbox submits "1" ticked and "0"
  # unticked (its hidden sidecar), while an absent `inat` param means the
  # checkbox was never rendered -- a form with no field code in play.
  # Absent must leave the value alone: unwrapping there would strip a
  # link off observations whose form never offered the box.
  def resolve_other_codes_note
    codes = @observation.notes[:Other_Codes].to_s.strip
    return if codes.blank?

    case params[:inat]
    when "1" then wrap_inat_code(codes)
    when "0" then @observation.notes[:Other_Codes] =
                    FieldSlipNotesBuilder.inat_code(codes)
    end
  end

  # Skips a value that is already a link, so editing a saved observation
  # with the box still ticked doesn't nest one link in another.
  def wrap_inat_code(codes)
    return if FieldSlipNotesBuilder.inat_link?(codes)

    @observation.notes[:Other_Codes] = FieldSlipNotesBuilder.inat_link(codes)
  end

  def resolve_alias_place_name
    location = alias_target(params.dig(:observation, :place_name), Location)
    return unless location

    @observation.location = location
    @observation.where = location.name
    @location = location
  end

  def resolve_alias_collector
    person = alias_person(params.dig(:observation, :collector))
    return unless person

    attrs = Observation.collector_attrs(person)
    @observation.collector = attrs[:collector]
    @observation.collector_user_id = attrs[:collector_user_id]
  end

  # A person alias names a User or a Participant.
  def alias_person(typed)
    alias_target(typed, User) || alias_target(typed, Participant)
  end

  # Aliases are unique per project, so more than one match means more than
  # one targeted project defines the same name. Expected to be very rare:
  # the most recently updated alias wins and the user is told which and
  # why, rather than the choice being silent.
  def alias_target(typed, target_type)
    typed = typed.to_s.strip
    return nil if typed.blank? || alias_project_ids.empty?

    matches = ProjectAlias.
              where(project_id: alias_project_ids, name: typed,
                    target_type: target_type.name).
              includes(:project, :target).
              order(updated_at: :desc, id: :desc).to_a
    return nil if matches.empty?

    flash_ambiguous_alias(typed, matches) if matches.many?
    matches.first.target
  end

  # Names the value it resolved to, not just the project it came from —
  # the point of the warning is to let the user see whether the winner is
  # the one they meant.
  def flash_ambiguous_alias(typed, matches)
    winner = matches.first
    flash_warning(
      :form_observations_ambiguous_alias.t(
        value: winner.target.format_name,
        name: typed,
        project: winner.project.title,
        others: matches.drop(1).map { |a| a.project.title }.join(", ")
      )
    )
  end

  # Whose aliases apply: the projects checked on the form, the field
  # slip's own project whether or not it is checked (a scanned slip is
  # the whole point), and — for a slip that already has an occurrence —
  # the projects its observations belong to, since an occurrence's
  # members share project membership.
  def alias_project_ids
    @alias_project_ids ||= begin
                             slip = field_slip_for_code(params[:field_code])
                             ids = Array(params.dig(:observation,
                                                    :project_ids)).map(&:to_i)
                             ids << slip.project_id if slip&.project_id
                             ids.concat(occurrence_project_ids(slip))
                             ids.reject(&:zero?).uniq
                           end
  end

  def occurrence_project_ids(slip)
    occurrence = slip&.occurrence
    return [] unless occurrence

    occurrence.observations.flat_map(&:project_ids)
  end
end
