# frozen_string_literal: true

module Views::Controllers::Projects::CollectorReviews
  # "3 of 120" with Previous and Next, for review pages that show one
  # item at a time.
  class Pager < Views::Base
    prop :position, Integer
    prop :total, Integer
    prop :path, Proc

    def view_template
      p(class: "collector-review-pager") do
        render_step(:prev.ti, @position - 1) if @position.positive?
        whitespace
        plain(:collector_review_position.l(n: @position + 1, total: @total))
        whitespace
        render_step(:next.ti, @position + 1) if @position + 1 < @total
      end
    end

    private

    def render_step(name, position)
      Link(type: :get, name:, target: @path.call(position))
    end
  end
end
