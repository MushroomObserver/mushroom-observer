# frozen_string_literal: true

module RuboCop
  module Cop
    module MO
      # System tests must not call `sleep` to wait for the UI to
      # settle -- when a test then fails, the failure reads as "not
      # enough sleep" instead of naming what broke. Assert on the
      # specific DOM/state change instead (see
      # .claude/rules/system_test_flakiness.md and
      # .claude/rules/system_test_state_polling.md).
      #
      # No exception is built into this cop -- every call site,
      # including a poll loop's interval sleep, needs a
      # `# rubocop:disable`/`# rubocop:enable` pair (or
      # `# rubocop:disable-next` for a single line) with a comment
      # explaining why no DOM-based wait covers it.
      #
      # @example
      #   # bad
      #   click_button("Save")
      #   sleep(1)
      #   assert_selector(".flash-success")
      #
      #   # good
      #   click_button("Save")
      #   assert_selector(".flash-success", wait: 5)
      class NoSleepInSystemTests < Base
        MSG = "Don't call `sleep` in a system test -- assert on the " \
              "specific DOM/state change instead. If no DOM-based " \
              "wait exists for this, wrap the call in a " \
              "`# rubocop:disable`/`# rubocop:enable` pair (or " \
              "`# rubocop:disable-next` for a single line) with a " \
              "comment explaining why -- see " \
              ".claude/rules/system_test_flakiness.md and " \
              ".claude/rules/system_test_state_polling.md."

        RESTRICT_ON_SEND = [:sleep].freeze

        def on_send(node)
          return unless node.receiver.nil?

          add_offense(node)
        end
      end
    end
  end
end
