# frozen_string_literal: true

# The Project Analytics tab: tables of Occurrence counts, each count
# linking to the Observation index filtered to the Observations behind
# it, where a filter can express it.
module Views::Controllers::Projects::Analytics
  class Index < Views::FullPageBase
    prop :project, ::Project
    prop :analytics, ::Project::Analytics

    # A table row: a label, then [count, path or nil] pairs.
    Row = Data.define(:label, :cells)

    def view_template
      container_class(:wide)
      content_padding(:panels)
      add_project_banner(@project)

      render_table(:project_analytics_overview, overview_rows)
      render_slip_sections if @analytics.slip_units.any?
      render_table(:project_analytics_specimens, specimen_rows,
                   headers: [:project_analytics_with,
                             :project_analytics_without])
    end

    private

    def render_slip_sections
      render_table(:project_analytics_slips, slip_rows)
      render_table(:project_analytics_key_data, key_data_rows,
                   headers: [:project_analytics_filled,
                             :project_analytics_empty])
      render_site_help
      render_unspecific_locations
      render_table(:project_analytics_slip_fields, slip_field_rows,
                   headers: [:project_analytics_filled,
                             :project_analytics_empty])
    end

    def render_table(title, rows, headers: [:project_analytics_count])
      return if rows.empty?

      h4(class: "mt-4") { plain(title.l) }
      Table(rows, variant: :striped,
                  identifier: title.to_s.delete_prefix("project_")) do |t|
        t.column(first_header(headers)) { |row| plain(row.label) }
        add_count_columns(t, headers)
      end
    end

    def add_count_columns(table, headers)
      headers.each_with_index do |header, idx|
        table.column(header.l, align: :right) do |row|
          render_count(*row.cells[idx])
        end
      end
    end

    def first_header(headers)
      headers == [:project_analytics_count] ? "" : :project_analytics_field.l
    end

    def render_count(count, path = nil)
      return plain(count.to_s) if path.nil? || count.zero?

      Link(type: :get, name: count.to_s, target: path)
    end

    def render_site_help
      p(class: "help-note") do
        plain(:project_analytics_specific_site_help.l(
                area: Project::Analytics::SPECIFIC_AREA
              ))
      end
    end

    def render_unspecific_locations
      locations = @analytics.unspecific_locations
      return if locations.empty?

      p(class: "mt-3") { plain(:project_analytics_unspecific_locations.l) }
      ul(id: "unspecific_locations") do
        locations.each do |location, count|
          li { render_unspecific_location(location, count) }
        end
      end
    end

    def render_unspecific_location(location, count)
      Link(type: :get, name: location.display_name,
           target: obs_path(has_field_slips: true, has_public_lat_lng: false,
                            locations: { lookup: [location.id] }))
      plain(": #{count}")
    end

    def overview_rows
      [row(:project_analytics_observations,
           [@analytics.observation_count, obs_path]),
       row(:project_analytics_occurrences, [@analytics.unit_count]),
       row(:project_analytics_excluded,
           [@analytics.excluded_count,
            observations_path(project_excluded: @project.id)])]
    end

    def slip_rows
      [row(:project_analytics_on_slip,
           [@analytics.slip_units.size, obs_path(has_field_slips: true)]),
       row(:project_analytics_occurrence_without_slip,
           [@analytics.occurrence_without_slip_count,
            obs_path(has_occurrence: true, has_field_slips: false)]),
       row(:project_analytics_no_occurrence,
           [@analytics.no_occurrence_count,
            obs_path(has_occurrence: false, has_field_slips: false)]),
       row(:project_analytics_slips_without_read,
           [@analytics.slips_without_read_count]),
       row(:project_analytics_slips_blank_collector,
           [@analytics.slips_with_blank_collector_count])]
    end

    def key_data_rows
      total = @analytics.slip_units.size
      [[:project_analytics_collector, @analytics.collector_count],
       [:project_analytics_specific_site, @analytics.specific_site_count],
       [:project_analytics_gps, @analytics.gps_count]].map do |tag, filled|
        row(tag, [filled], [total - filled])
      end
    end

    def slip_field_rows
      total = @analytics.slip_units.size
      @analytics.slip_field_counts.map do |key, filled|
        field = key.to_s
        Row.new(label: field.tr("_", " "),
                cells: [[filled, slip_obs_path(has_notes_fields: field)],
                        [total - filled,
                         slip_obs_path(lacks_notes_fields: field)]])
      end
    end

    def specimen_rows
      total = @analytics.unit_count
      sequences = @analytics.sequence_count
      records = @analytics.fungarium_record_count
      [row(:project_analytics_sequences,
           [sequences, obs_path(has_sequences: true)],
           [total - sequences, obs_path(has_sequences: false)]),
       row(:project_analytics_fungarium_records, [records],
           [total - records])]
    end

    def row(tag, *cells) = Row.new(label: tag.l, cells:)

    def slip_obs_path(**) = obs_path(has_field_slips: true, **)

    def obs_path(**) = observations_path(project: @project.id, **)
  end
end
