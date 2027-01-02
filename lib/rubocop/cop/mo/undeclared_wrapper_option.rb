# frozen_string_literal: true

module RuboCop
  module Cop
    module MO
      # Flags a `wrapper_options[:key]` / `.fetch(:key)` / `.dig(:key)`
      # read (on `wrapper_options` or `@wrapper_options`) inside an
      # `app/components/application_form/*_field.rb` field class where
      # `:key` isn't recognized -- not listed in this file's
      # `self.wrapper_options_keys` method, and not part of the keys
      # shared by every field type (`KNOWN_BASE_KEYS` below).
      #
      # `field_helpers.rb`'s generic `*_field` helper methods
      # (`checkbox_field`, `text_field`, etc.) slice a caller's options
      # into `wrapper_options:`/plain HTML attributes using the target
      # field class's `self.wrapper_options_keys` -- a key that class
      # reads but doesn't declare there is dropped silently instead of
      # reaching the field, with no error. See
      # .claude/rules/params_to_literal_props.md's sibling problem and
      # the `label_row_class` incident this cop was added after: a new
      # wrapper option landed on `CheckboxField` without updating the
      # (then-shared, now per-class) option allowlist, and the
      # resulting centering fix did nothing, with no error raised.
      #
      # `KNOWN_BASE_KEYS` mirrors
      # `Components::ApplicationForm::BASE_WRAPPER_OPTIONS`
      # (app/components/application_form/field_helpers.rb). A cop runs
      # as plain AST analysis with no access to the loaded app, so it
      # can't read that constant directly -- keep the two lists in
      # sync by hand. A key added to `BASE_WRAPPER_OPTIONS` but not
      # mirrored here produces a false-positive offense on every field
      # class that reads it, which is the point: that failure mode is
      # visible and local, unlike the silent drop this cop exists to
      # catch.
      #
      # @example
      #   # bad -- :label_row_class not declared anywhere in this file
      #   class CheckboxField < Superform::Rails::Components::Checkbox
      #     def label_row_class
      #       wrapper_options[:label_row_class]
      #     end
      #   end
      #
      #   # good
      #   class CheckboxField < Superform::Rails::Components::Checkbox
      #     def self.wrapper_options_keys
      #       BASE_WRAPPER_OPTIONS + [:label_row_class]
      #     end
      #
      #     def label_row_class
      #       wrapper_options[:label_row_class]
      #     end
      #   end
      class UndeclaredWrapperOption < Base
        MSG = "wrapper_options[:%<key>s] is read here, but :%<key>s " \
              "isn't declared in this file's `self.wrapper_options_keys` " \
              "or in the shared base set -- it will be dropped silently " \
              "by field_helpers.rb's generic *_field helper instead of " \
              "reaching this field. Add :%<key>s to this class's " \
              "`self.wrapper_options_keys` (see " \
              "lib/rubocop/cop/mo/undeclared_wrapper_option.rb)."

        KNOWN_BASE_KEYS = Set.new(
          [:label, :label_colon, :help, :help_collapse, :help_well,
           :help_placement, :prefs, :inline, :wrap_class, :wrap_data,
           :label_appends, :button, :button_data, :button_text,
           :button_href, :button_type, :button_variant, :button_size,
           :button_target, :button_rel, :button_title, :button_icon,
           :addon, :addon_position, :label_class, :label_data,
           :label_aria, :label_sr_only]
        ).freeze

        def_node_matcher :wrapper_options_read?, <<~PATTERN
          {
            (send {(send nil? :wrapper_options) (ivar :@wrapper_options)}
                  {:[] :fetch :dig} (sym $_key) ...)
            (index {(send nil? :wrapper_options) (ivar :@wrapper_options)}
                   (sym $_key))
          }
        PATTERN

        def on_new_investigation
          @declared_keys = Set.new(find_declared_keys)
        end

        def on_send(node)
          check(node)
        end

        def on_index(node)
          check(node)
        end

        private

        def check(node)
          key = wrapper_options_read?(node)
          return unless key
          return if KNOWN_BASE_KEYS.include?(key) ||
                    @declared_keys.include?(key)

          add_offense(node, message: format(MSG, key: key))
        end

        def find_declared_keys
          root = processed_source.ast
          return [] unless root

          defs_node = root.each_descendant(:defs).find do |n|
            n.method?(:wrapper_options_keys) && n.receiver&.self_type?
          end
          return [] unless defs_node

          defs_node.each_descendant(:sym).map(&:value)
        end
      end
    end
  end
end
