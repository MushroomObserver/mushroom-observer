# frozen_string_literal: true

# The Project Analytics tab: tables of counts, each linking to the
# Observation index filtered to the Observations behind it, where a
# filter can express it.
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
      render_table(:project_analytics_specimens, specimen_rows,
                   headers: [:project_analytics_with,
                             :project_analytics_without])
      render_slip_sections if @project.field_slip_prefix.present?
    end

    private

    def render_slip_sections
      render_table(:project_analytics_slips, slip_rows)
      render_table(:project_analytics_key_data, key_data_rows,
                   headers: [:project_analytics_filled,
                             :project_analytics_empty])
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

    def overview_rows
      [row(:project_analytics_observations,
           [@analytics.observation_count, obs_path]),
       row(:project_analytics_duplicates,
           [@analytics.duplicate_count, obs_path(has_occurrence: true)]),
       row(:project_analytics_excluded,
           [@analytics.excluded_count,
            observations_path(project_excluded: @project.id)])]
    end

    def slip_rows
      [row(:project_analytics_slips_recorded,
           [@analytics.slip_units.size, obs_path(has_field_slips: true)]),
       row(:project_analytics_without_slips,
           [@analytics.without_slip_count, obs_path(has_field_slips: false)])]
    end

    def key_data_rows
      [filled_row(:project_analytics_collector, @analytics.collector_count,
                  :occurrence_has_collector),
       row(:project_analytics_specific_site, [@analytics.specific_site_count],
           [unspecific_count, unspecific_path]),
       filled_row(:project_analytics_gps, @analytics.gps_count,
                  :occurrence_has_lat_lng)]
    end

    # A slip row whose filled and empty counts are one filter, true and false.
    def filled_row(tag, filled, filter)
      row(tag, [filled, slip_obs_path(filter => true)],
          [slip_total - filled, slip_obs_path(filter => false)])
    end

    def unspecific_count = slip_total - @analytics.specific_site_count

    def unspecific_path
      slip_obs_path(occurrence_has_lat_lng: false,
                    occurrence_at_locations:
                      @analytics.unspecific_location_ids)
    end

    def slip_total = @analytics.slip_units.size

    def slip_field_rows
      total = slip_total
      @analytics.slip_field_counts.map do |key, filled|
        field = key.to_s
        Row.new(
          label: field.tr("_", " "),
          cells: [[filled, slip_obs_path(occurrence_has_notes_fields: field)],
                  [total - filled,
                   slip_obs_path(occurrence_lacks_notes_fields: field)]]
        )
      end
    end

    def specimen_rows
      total = @analytics.observation_count
      sequences = @analytics.sequence_count
      records = @analytics.fungarium_record_count
      [row(:project_analytics_sequences,
           [sequences, obs_path(occurrence_has_sequences: true)],
           [total - sequences, obs_path(occurrence_has_sequences: false)]),
       row(:project_analytics_fungarium_records,
           [records, obs_path(occurrence_has_herbarium_records: true)],
           [total - records,
            obs_path(occurrence_has_herbarium_records: false)])]
    end

    def row(tag, *cells) = Row.new(label: tag.l, cells:)

    def slip_obs_path(**) = obs_path(has_field_slips: true, **)

    def obs_path(**) = observations_path(project: @project.id, **)
  end
end
