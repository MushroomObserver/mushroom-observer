# frozen_string_literal: true

# The Project Analytics tab: tables of counts, each linking to the
# Observation index filtered to the Observations behind it, where a
# filter can express it. Beside each row a bar shows its counts on one
# scale for the whole page, where Distinct Observations is a full bar.
module Views::Controllers::Projects::Analytics
  class Index < Views::FullPageBase
    prop :project, ::Project
    prop :analytics, ::Project::Analytics

    # A table row: a label, then [count, path or nil] pairs. A row
    # whose count is not a share of the Project's Observations has no
    # bar.
    Row = Data.define(:label, :cells, :bar) do
      def initialize(label:, cells:, bar: true) = super
    end

    WITH_WITHOUT = [:project_analytics_with, :project_analytics_without].freeze
    FILLED_EMPTY = [:project_analytics_filled, :project_analytics_empty].freeze
    BAR_LEVELS = [:success, :danger].freeze

    def view_template
      container_class(:wide)
      content_padding(:panels)
      add_project_banner(@project)

      render_table(:project_analytics_overview, overview_rows)
      render_table(:project_analytics_attached_records, attached_rows,
                   headers: WITH_WITHOUT)
      render_table(:project_analytics_location_data, location_rows,
                   headers: FILLED_EMPTY)
      return if @project.field_slip_prefix.blank?

      render_table(:project_analytics_field_slip_data, field_slip_rows,
                   headers: FILLED_EMPTY, label: :project_analytics_field)
    end

    private

    def render_table(title, rows, headers: [:project_analytics_count],
                     label: nil)
      return if rows.empty?

      h4(class: "mt-4") { plain(title.l) }
      Table(rows, variant: :striped, class: "analytics-table",
                  wrap_class: "analytics-panel",
                  identifier: title.to_s.delete_prefix("project_")) do |t|
        t.column(label&.l, class: "analytics-label") { |row| plain(row.label) }
        add_count_columns(t, headers)
        t.column(nil, class: "analytics-bar-cell") { |row| render_bar(row) }
      end
    end

    # One count column is as wide as two, so every table's bars start
    # at the same place.
    def add_count_columns(table, headers)
      width = headers.one? ? "analytics-counts" : "analytics-count"
      headers.each_with_index do |header, idx|
        table.column(header.l, align: :right, class: width) do |row|
          render_count(*row.cells[idx])
        end
      end
    end

    def render_count(count, path = nil)
      return plain(count.to_s) if path.nil? || count.zero?

      Link(type: :get, name: count.to_s, target: path)
    end

    def render_bar(row)
      return unless row.bar && full_bar.positive?

      segments = row.cells.map(&:first).zip(BAR_LEVELS).map do |count, level|
        [(100.0 * count / full_bar).round(2), level]
      end
      ProgressBar(segments:, class: "analytics-bar", aria_hidden: "true")
    end

    def full_bar = @analytics.observation_count

    def overview_rows
      [row(:project_analytics_observations,
           [@analytics.observation_count, obs_path]),
       row(:project_analytics_duplicates,
           [@analytics.duplicate_count, obs_path(has_occurrence: true)]),
       Row.new(label: :project_analytics_excluded.l,
               cells: [[@analytics.excluded_count,
                        observations_path(project_excluded: @project.id)]],
               bar: false)]
    end

    def attached_rows
      [with_row(:project_analytics_images, @analytics.image_count,
                :occurrence_has_images),
       slips_row,
       with_row(:project_analytics_sequences, @analytics.sequence_count,
                :occurrence_has_sequences),
       with_row(:project_analytics_fungarium_records,
                @analytics.fungarium_record_count,
                :occurrence_has_herbarium_records)].compact
    end

    def slips_row
      return if @project.field_slip_prefix.blank?

      with_row(:project_analytics_slips, slip_total, :has_field_slips)
    end

    def location_rows
      [row(:project_analytics_specific_site,
           [@analytics.specific_site_count],
           [unspecific_count, unspecific_path]),
       with_row(:project_analytics_gps, @analytics.gps_count,
                :occurrence_has_lat_lng)]
    end

    # A row whose two counts are one filter, true and false, over every
    # distinct Observation.
    def with_row(tag, with, filter)
      row(tag, [with, obs_path(filter => true)],
          [full_bar - with, obs_path(filter => false)])
    end

    def unspecific_count = full_bar - @analytics.specific_site_count

    def unspecific_path
      obs_path(occurrence_has_lat_lng: false,
               occurrence_at_locations: @analytics.unspecific_location_ids)
    end

    def slip_total = @analytics.slip_units.size

    def field_slip_rows = [collector_row] + slip_field_rows

    def collector_row
      filled = @analytics.collector_count
      row(:project_analytics_collector,
          [filled, slip_obs_path(occurrence_has_slip_collector: true)],
          [slip_total - filled,
           slip_obs_path(occurrence_has_slip_collector: false)])
    end

    def slip_field_rows
      @analytics.slip_field_counts.map do |key, filled|
        field = key.to_s
        Row.new(
          label: field.tr("_", " "),
          cells: [[filled, slip_obs_path(occurrence_has_notes_fields: field)],
                  [slip_total - filled,
                   slip_obs_path(occurrence_lacks_notes_fields: field)]]
        )
      end
    end

    def row(tag, *cells) = Row.new(label: tag.l, cells:)

    def slip_obs_path(**) = obs_path(has_field_slips: true, **)

    def obs_path(**) = observations_path(project: @project.id, **)
  end
end
