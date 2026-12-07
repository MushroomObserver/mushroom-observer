# frozen_string_literal: true

# The result total that heads an index's filter caption. Wrapped the
# way the caption params beside it are: inline in the truncated
# caption, as a block in the expanded one, where each param is a block
# too.
module Views::Layouts
  class Header::IndexBar::ResultCount < Views::Base
    prop :count, Integer
    prop :inline, _Boolean, default: true

    def view_template
      send(@inline ? :span : :div, class: "text-muted result-count") do
        plain(count_tag.l(count: @count))
      end
      plain(" · ") if @inline
    end

    private

    # MO's i18n has no count-aware plural mechanism, so the singular is
    # a separate key, as the project-alert email subjects are.
    def count_tag
      return :pagination_num_results_one if @count == 1

      :pagination_num_results
    end
  end
end
