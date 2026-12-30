# frozen_string_literal: true

module Views::Controllers::Participants
  # Paginated Participants index, visible or hidden.
  class Index < Views::FullPageBase
    prop :query, ::Query
    prop :pagination_data, ::PaginationData
    prop :objects, _Array(::Participant)
    prop :hidden, _Boolean, default: false

    def view_template
      add_page_title(title)
      add_pagination(@pagination_data)
      add_context_nav(::Tab::Participant::IndexNav.new(hidden: @hidden))
      container_class(:text)

      PaginatedResults { render_list }
    end

    private

    def title
      @hidden ? :participant_index_hidden.t : :participant_index.t
    end

    def render_list
      ListGroup do |list|
        @objects.each do |participant|
          list.item { render(Item.new(participant: participant)) }
        end
      end
    end
  end
end
