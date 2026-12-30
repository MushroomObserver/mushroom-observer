# frozen_string_literal: true

# The Names already proposed for the Observations the slip photo is on,
# one panel per Occurrence and one per Observation outside an
# Occurrence. Observations in an Occurrence share their Namings, so one
# panel covers them. Links open in a new tab, leaving the form's
# unsaved edits in place.
module Views::Controllers::Images::FieldSlipExtracts
  class Edit::NamePanels < Views::Base
    prop :image, ::Image
    prop :user, ::User

    def view_template
      groups.each { |observations| render_panel(observations) }
    end

    private

    # An Occurrence's panel names all its Observations, including those
    # the photo isn't on.
    def groups
      @image.observations.includes(occurrence: :observations).sort_by(&:id).
        map { |obs| obs.occurrence&.observations&.sort_by(&:id) || [obs] }.
        uniq
    end

    def render_panel(observations)
      primary = primary_for(observations)
      Panel(id: "field_slip_extract_names_#{primary.id}") do |panel|
        panel.with_heading { render_heading(observations) }
        panel.with_body { render_names(primary) }
      end
    end

    # The Observations in an Occurrence can disagree on the consensus
    # (a bug), so the Occurrence's primary speaks for them, as on the
    # Observation page.
    def primary_for(observations)
      occurrence = observations.first.occurrence
      return observations.first unless occurrence

      observations.find { |obs| obs.id == occurrence.primary_observation_id } ||
        observations.first
    end

    def render_heading(observations)
      plain(observations.one? ? :observation.ti : :observations.ti)
      whitespace
      observations.each_with_index do |obs, index|
        plain(", ") if index.positive?
        Link(type: :get, name: obs.id.to_s,
             target: permanent_observation_path(obs.id), new_tab: true)
      end
    end

    def render_names(primary)
      namings = ordered_namings(primary)
      return plain(:field_slip_extract_no_proposed_names.l) if namings.empty?

      namings.each { |naming| div { render_name(naming) } }
    end

    # The consensus first; the order of the rest is not meaningful.
    def ordered_namings(primary)
      merged = ::Observation::NamingConsensus.new(primary).merged_namings
      merged.sort_by do |naming|
        [naming.name.id == primary.name_id ? 0 : 1, -naming.vote_cache.to_f]
      end
    end

    def render_name(naming)
      ::Textile.register_name(naming.name)
      Link(type: :object, object: naming.name,
           name: naming.display_name_brief_authors(@user).t.small_author,
           target: "_blank", rel: "noopener noreferrer")
    end
  end
end
