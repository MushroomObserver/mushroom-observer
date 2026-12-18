# frozen_string_literal: true

# Observations search form and help.
#
# Route: `observations_search_path`, `new_observations_search_path`
# Only one action here. Call namespaced controller actions with a hash like
# `{ controller: "/observations/search", action: :create }`
module Observations
  class SearchController < ApplicationController
    include ::Searchable

    before_action :login_required

    # Both `show` and `new` override the `Searchable` mixin's defaults
    # so the `format.html` / `format.turbo_stream` paths render the
    # Phlex views directly.
    def show
      respond_to do |format|
        format.turbo_stream do
          render(turbo_stream: turbo_stream.update(
            :search_bar_help, help_phlex_view
          ))
        end
        format.html do
          render(Views::Controllers::Observations::Search::Show.new)
        end
      end
    end

    def new
      if params[:advanced_retired].present?
        flash_notice(:search_advanced_retired_notice.t)
      end
      @context = params[:local] == "false" ? :dropdown : :page
      set_up_form_field_groupings
      @search = build_search_query
      respond_to do |format|
        format.turbo_stream { render(turbo_stream: turbo_stream_update) }
        format.html { render(new_phlex_view) }
      end
    end

    PERMITTED_SEARCH_PARAMS = [
      :date,
      :created_at,
      :updated_at,
      :names,
      :confidence,
      :has_name,
      :lichen,
      :within_locations,
      :has_public_lat_lng,
      :has_lat_lng,
      :is_collection_location,
      :region,
      :in_box,
      :has_specimen,
      :has_sequences,
      :has_herbarium_records,
      :has_collector,
      :has_images,
      :has_field_slips,
      :has_occurrence,
      :has_collection_numbers,
      :has_notes,
      :has_notes_fields,
      :lacks_notes_fields,
      :notes_has,
      :has_comments,
      :comments_has,
      :by_users,
      :projects,
      :herbaria,
      :species_lists,
      :project_lists,
      :external_sites
    ].freeze

    def permitted_search_params
      PERMITTED_SEARCH_PARAMS
    end

    def nested_names_params
      [
        :lookup,
        :include_synonyms,
        :include_subtaxa,
        :include_immediate_subtaxa,
        :exclude_original_names,
        :include_all_name_proposals,
        :exclude_consensus
      ].freeze
    end

    def fields_preferring_ids
      [:by_users, :projects, :herbaria, :project_lists, :species_lists,
       :within_locations]
    end

    def fields_with_range
      [:confidence]
    end

    # def fields_with_requirements
    #   [{ names: [:include_synonyms, :include_subtaxa,
    #              :include_immediate_subtaxa, :exclude_original_names,
    #              :include_all_name_proposals, :exclude_consensus] }]
    # end

    # This is the list of fields that are displayed in the search form. In the
    # template, each hash is interpreted as a column, and each key is a
    # panel_body (either shown or hidden) with an array of fields or field
    # pairings.
    FIELD_COLUMNS = [
      {
        name: {
          shown: [:names],
          # NOTE: These appear via js if names[:lookup] input has any value.
          # See SearchHelper#autocompleter_with_conditional_fields
          # conditional: [[:include_subtaxa, :include_synonyms],
          #               [:include_all_name_proposals, :exclude_consensus]],
          collapsed: [:confidence, [:has_name, :lichen]]
        },
        location: {
          shown: [:within_locations],
          collapsed: [[:has_public_lat_lng, :is_collection_location],
                      :has_lat_lng, :region]
        }
      },
      {
        dates: { shown: [:date], collapsed: [:created_at, :updated_at] },
        detail: {
          shown: [],
          collapsed: [[:has_specimen, :has_sequences],
                      [:has_herbarium_records, :has_collector],
                      [:has_images, :has_field_slips],
                      [:has_occurrence, :has_collection_numbers],
                      [:has_notes, :has_notes_fields],
                      :lacks_notes_fields,
                      [:notes_has, :has_comments],
                      :comments_has]
        },
        connected: {
          shown: [:by_users, :projects],
          collapsed: [:herbaria, :species_lists, :external_sites,
                      :project_lists]
        }
      }
    ].freeze

    private

    def new_phlex_view
      Views::Controllers::Observations::Search::New.new(
        search: @search, context: @context
      )
    end

    def help_phlex_view
      Views::Controllers::Observations::Search::Help.new
    end

    # This is the list of fields that are displayed in the search form. In the
    # template, each hash is interpreted as a column, and each key is a
    # panel_body (either shown or hidden) with an array of fields or field
    # pairings.
    def set_up_form_field_groupings
      @field_columns = FIELD_COLUMNS
    end
  end
end
