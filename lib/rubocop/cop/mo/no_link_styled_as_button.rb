# frozen_string_literal: true

module RuboCop
  module Cop
    module MO
      # A Phlex view must not pass `button:` to `Link(...)` (or
      # `Components::Link*.new(...)`) to make a navigational link look
      # like a button, for a `type:` that `Components::Button` already
      # has a matching subclass for (`Button::Get`, `Button::Edit`,
      # `Button::New`, `Button::Download`, `Button::External`,
      # `Button::ModalToggle`, `Button::CollapseToggle`) -- call
      # `Button(type: ..., ...)` directly instead.
      #
      # Not every `Link` type has a `Button` sibling -- `:active`,
      # `:location`, `:object`, and `:user` are Link-only concepts
      # (a styled link to a model/page, not a GET-shortcut or
      # behavioral button shape), so `button:` there is the only
      # framing mechanism and stays unflagged.
      #
      # Scoped via this cop's Include/Exclude in .rubocop.yml to
      # app/views only -- `Components::Button::Get` and its siblings
      # are implemented as `Components::Link::*` subclasses that pass
      # `button:` internally (see `app/components/button/get.rb`),
      # which is the intended use of this prop.
      #
      # @example
      #   # bad
      #   Link(type: :get, name: "Edit", target: path, button: :default)
      #   Components::Link::Get.new(tab: tab, button: :outline)
      #
      #   # good
      #   Button(type: :get, name: "Edit", target: path)
      #
      #   # fine -- :user has no Button equivalent
      #   Link(type: :user, user: user, button: :link)
      class NoLinkStyledAsButton < Base
        MSG = "Don't pass `button:` to `Link(...)` in a view -- call " \
              "`Button(type: ..., ...)` (Components::Button) instead, " \
              "which already has a subclass for this."

        RESTRICT_ON_SEND = [:Link, :new].freeze

        # Link `type:` values with a matching Button subclass --
        # Button's DISPATCH intersected with Link's. A `type:` outside
        # this set (or a `Components::Link::<X>.new` whose `<X>` isn't
        # in RECEIVER_SUFFIXES) has no Button sibling, so `button:`
        # there is a legitimate, intentional choice, not a missed
        # `Button` call.
        TYPES_WITH_BUTTON_EQUIVALENT = [
          :get, :edit, :new, :download, :external, :modal, :collapse_toggle
        ].freeze

        RECEIVER_SUFFIXES = %w[
          Get Edit New Download External Modal CollapseToggle
        ].freeze

        def on_send(node)
          return if node.method?(:new) && !link_receiver?(node)

          pair = button_pair(node)
          return unless pair
          return unless button_equivalent_exists?(node)

          add_offense(pair)
        end

        private

        # `Components::Link`, `Components::Link::Get`, `::Link`, etc. --
        # any const path whose name contains `Link` as a segment.
        # Matches loosely on the constant's name rather than fully
        # resolving the namespace, same tradeoff NoRawBootstrapComponent's
        # sibling cops make.
        def link_receiver?(node)
          receiver = node.receiver
          return false unless receiver&.const_type?

          /(?:^|::)Link(?:::|$)/.match?(receiver.source)
        end

        def button_pair(node)
          node.arguments.each do |arg|
            next unless arg.hash_type?

            pair = arg.pairs.find do |p|
              p.key.sym_type? && p.key.value == :button
            end
            return pair if pair
          end
          nil
        end

        def button_equivalent_exists?(node)
          if node.method?(:new)
            receiver_has_button_equivalent?(node.receiver)
          else
            type_has_button_equivalent?(node)
          end
        end

        # A bare `Link(name: ..., button: ...)` with no `type:` is the
        # base, untyped Link -- Button's untyped/base form is its
        # equivalent, so this stays flagged too (absent counts as a
        # match, not an exemption).
        def type_has_button_equivalent?(node)
          type_value = type_kwarg_value(node)
          return true if type_value.nil?

          TYPES_WITH_BUTTON_EQUIVALENT.include?(type_value)
        end

        def type_kwarg_value(node)
          node.arguments.each do |arg|
            next unless arg.hash_type?

            pair = arg.pairs.find do |p|
              p.key.sym_type? && p.key.value == :type
            end
            next unless pair
            next unless pair.value.sym_type?

            return pair.value.value
          end
          nil
        end

        def receiver_has_button_equivalent?(receiver)
          suffix = receiver.source.split("::").last
          return true if suffix == "Link"

          RECEIVER_SUFFIXES.include?(suffix)
        end
      end
    end
  end
end
