# frozen_string_literal: true

#   :manage_species_lists
# Linked from observation_tabs_helper, maybe should also link from spl :show?
# Table of links for dealing with a list of obs line by line, can add or remove
#
module Observations
  # Add or remove one Observation from the Observation List
  class SpeciesListsController < ApplicationController
    before_action :login_required

    ###########################################################################
    # :manage_species_lists
    #
    # Form (table of post_button links) to let user add/remove one observation
    # at a time from a species_list.
    def edit
      return unless (@observation = find_observation!)

      set_list_ivars
      render_edit_view
    end

    def update
      return unless (@species_list = find_species_list!) &&
                    (@observation = find_observation!)
      return unless permission_to_edit?

      set_list_ivars
      add_observation_to_species_list(@species_list, @observation)
    end

    def destroy
      return unless (@species_list = find_species_list!) &&
                    (@observation = find_observation!)
      return unless permission_to_edit?

      set_list_ivars
      remove_observation_from_species_list(@species_list, @observation)
    end

    private

    def permission_to_edit?
      return true if permission!(@species_list)

      redirect_with_query(permanent_observation_path(@observation.id))
      false
    end

    def render_edit_view(**render_opts)
      render(
        Views::Controllers::Observations::SpeciesLists::Edit.new(
          observation: @observation,
          all_lists: @all_lists,
          obs_lists: @obs_lists,
          other_lists: @other_lists
        ),
        **render_opts
      )
    end

    def set_list_ivars
      @all_lists = Query.lookup(
        :SpeciesList, editable_by_user: @user,
                      order_by: sort_order_from_params(:SpeciesList)
      )

      # Which of these lists already contain the observation, in ONE query
      # (its species_list_ids) instead of a per-list `observations.member?`
      # check — that was an N+1 across all the user's editable lists. Eager-
      # load :user and :location so the listing view doesn't reload them
      # per row (place_name -> location, the user link).
      member_ids = @observation.species_list_ids.to_set
      @obs_lists, @other_lists =
        @all_lists.results(include: [:user, :location]).
        partition { |list| member_ids.include?(list.id) }
    end

    def find_observation!
      find_or_goto_index(Observation, params[:id])
    end

    def find_species_list!
      find_or_goto_index_light(SpeciesList, params[:species_list_id])
    end

    # Used by manage_species_lists.
    def add_observation_to_species_list(species_list, observation)
      species_list.add_observation(observation)
      flash_notice(:runtime_species_list_add_observation_success.
        t(name: species_list.unique_format_name, id: observation.id))
      redirect_with_query(permanent_observation_path(observation.id))
    end

    # Used by manage_species_lists.
    def remove_observation_from_species_list(species_list, observation)
      species_list.remove_observation(observation)
      flash_notice(:runtime_species_list_remove_observation_success.
        t(name: species_list.unique_format_name, id: observation.id))
      redirect_with_query(permanent_observation_path(observation.id))
    end
  end
end
