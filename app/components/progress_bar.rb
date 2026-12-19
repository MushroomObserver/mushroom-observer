# frozen_string_literal: true

module Components
  # Bootstrap progress bar: one track holding segments laid end to end,
  # each a percentage of the track's width in a contextual color.
  #
  # @example A green segment followed by a red one
  #   ProgressBar(segments: [[60, :success], [25, :danger]])
  class ProgressBar < Base
    LEVELS = [:success, :info, :warning, :danger].freeze

    prop :segments, _Array(_Tuple(Numeric, _Union(*LEVELS)))
    prop :attributes, _Hash(Symbol, _Any), :**

    def view_template
      div(**mix({ class: "progress" }, @attributes)) do
        @segments.each do |percent, level|
          div(class: "progress-bar progress-bar-#{level}",
              style: "width: #{percent}%")
        end
      end
    end
  end
end
