# frozen_string_literal: true

module Views::Controllers::Projects::CollectorReviews
  # The Observations and slip reads of one collector string, as table
  # cells.
  module EntryCells
    SLIPS_SHOWN = 10

    private

    def render_observations(entry)
      ids = entry.observation_ids
      return plain("0") if ids.empty?

      Link(type: :get, name: ids.size.to_s,
           target: observations_path(id_in_set: ids))
    end

    # Each slip read by its slip code, in a new tab.
    def render_slips(entry)
      slips = entry.slips
      slips.first(SLIPS_SHOWN).each_with_index do |slip, idx|
        plain(", ") if idx.positive?
        Link(type: :get, name: slip_name(slip), new_tab: true,
             target: edit_image_field_slip_extract_path(slip.image_id))
      end
      render_more_slips(slips.size - SLIPS_SHOWN)
    end

    def slip_name(slip)
      slip.code || :collector_review_slip.l(id: slip.observation_id)
    end

    def render_more_slips(count)
      return unless count.positive?

      whitespace
      plain(:collector_review_more_slips.l(count:))
    end
  end
end
