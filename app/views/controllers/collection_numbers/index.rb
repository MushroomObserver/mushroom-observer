# frozen_string_literal: true

# Action template for the CollectionNumbers index.
#
# `CollectionNumbersController#render_index_view` overrides the
# `ApplicationController` default to render this class directly with
# explicit props.
module Views::Controllers::CollectionNumbers
  class Index < Views::FullPageBase
    prop :query, ::Query::CollectionNumbers
    prop :pagination_data, ::PaginationData
    prop :objects, _Array(::CollectionNumber)
    prop :user, ::User
    prop :observation, _Nilable(::Observation), default: nil

    def view_template
      container_class(:wide)
      add_index_title(@query)
      add_context_nav(
        Tab::CollectionNumber::IndexActions.new(observation: @observation)
      )
      add_sorter(@query, controller.index_sort_options)
      add_pagination(@pagination_data)

      PaginatedResults do
        render_rows_table if @objects.any?
      end
    end

    private

    def render_rows_table
      Table(@objects, variant: :striped) do |t|
        t.column(:collection_number.ti) { |cn| render_format_name_link(cn) }
        t.column(:observations.ti) { |cn| render_observation_links(cn) }
        t.column(nil) { |cn| render_actions(cn) }
      end
    end

    def render_actions(collection_number)
      InlineCRUDLinks(target: collection_number, observation: @observation,
                      user: @user)
    end

    def render_format_name_link(collection_number)
      i do
        Link(type: :object, object: collection_number,
             name: collection_number.format_name.t)
      end
    end

    def render_observation_links(collection_number)
      collection_number.observations.each_with_index do |obs, idx|
        plain(", ") if idx.positive?
        render_observation_link(obs)
      end
    end

    # format_name, not unique_format_name -- the badge already shows
    # the id (see Observations::Show::MatchingObservationsPanel for
    # the same convention).
    def render_observation_link(obs)
      Link(type: :get, name: obs.format_name.t,
           target: permanent_observation_path(obs)) do
        trusted_html(obs.format_name.t)
      end
      Badge(type: :id, object: obs, size: :md, class: "ml-2")
    end
  end
end
