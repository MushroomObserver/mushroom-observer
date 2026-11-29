# frozen_string_literal: true

module Views::Controllers::Account::APIKeys
  # Renders the account/api_keys index page table — the list of
  # the user's keys, with the "+ Add Key" accordion in a `<tfoot>`
  # row so it turbo-stream-replaces along with the rest of the
  # table instead of being left stale (still expanded, still
  # showing the just-submitted value) when only the table used to
  # be the turbo-stream target.
  # Shared between the index page render and the post-CUD
  # turbo_stream response (which replaces just this block).
  class Table < Views::Base
    prop :user, ::User

    def view_template
      render_keys_table
    end

    private

    # Most-used first, then by recency of last use, then by id.
    # Last-use delta is computed in Ruby (can't sort by
    # `now - last_used` in SQL easily) so we post-fetch sort.
    def sorted_keys
      @user.api_keys.sort_by do |key|
        last_use = begin
                     (Time.zone.now - key.last_used)
                   rescue StandardError
                     0
                   end
        [-key.num_uses, last_use, key.id]
      end
    end

    # Must stay `render(Components::Table.new(...))`, not bare
    # `Table(...)` Kit syntax -- this view class is itself named
    # `Table`, so Kit's constant lookup would recurse into itself
    # instead of resolving Components::Table (see commit 33fdc952e5
    # for the same bug with a view class named `Table`).
    def render_keys_table
      render(Components::Table.new(
               sorted_keys,
               id: "account_api_keys_table",
               variant: :striped, align_middle: true
             )) do |t|
        register_table_columns(t)
        t.footer { render_new_form_panel }
      end
    end

    def register_table_columns(table)
      register_status_columns(table)
      register_usage_columns(table)
      register_action_columns(table)
    end

    def register_status_columns(table)
      table.column(:account_api_keys_active_column_label.t) do |key|
        render_verified_or_activate(key)
      end
      table.column(:created.ti) { |key| key.created_at.web_date }
    end

    def register_usage_columns(table)
      table.column(:account_api_keys_last_used_column_label.t) do |key|
        key.last_used ? key.last_used.web_date : "--"
      end
      table.column(:account_api_keys_num_uses_column_label.t) do |key|
        key.num_uses.positive? ? key.num_uses : "--"
      end
      table.column(:api_key.ti, &:key)
    end

    def register_action_columns(table)
      table.column(:notes.ti) { |key| render_notes_accordion(key) }
      table.column("") { |key| render_remove_button(key) }
    end

    def render_verified_or_activate(key)
      div(id: "api_key_#{key.id}") do
        if key.verified
          render_verified_check_box(key)
        else
          Button(type: :patch,
                 name: :activate.ti,
                 target: account_activate_api_key_path(key.id),
                 id: "activate_api_key_#{key.id}")
        end
      end
    end

    # Read-only ✓ for verified keys, rendered via CheckboxField
    # so the markup stays in lockstep with form-mode checkboxes
    # (BS3/4/5 migration changes one file, not many). The
    # `disabled:` mode skips the hidden sidecar.
    def render_verified_check_box(key)
      render(Components::ApplicationForm::CheckboxField.new(
               Components::ApplicationForm::FieldProxy.new(
                 nil, "verified_key_#{key.id}", true
               ),
               wrapper_options: { label: false, wrap_class: "my-0" },
               disabled: true
             ))
    end

    def render_notes_accordion(key)
      Accordion(id: "notes_#{key.id}", class: "m-0") do |accordion|
        accordion.with_pane(id: "view_notes_#{key.id}_container",
                            expanded: true) { render_view_notes(key) }
        accordion.with_pane(id: "edit_notes_#{key.id}_container") do
          render_edit_notes_form(key)
        end
      end
    end

    def render_view_notes(key)
      span(class: "current_notes mr-4") { trusted_html(key.notes.t) }
      Button(type: :collapse_toggle,
             target_id: "edit_notes_#{key.id}_container",
             icon: :edit,
             closed_text: " #{:edit.ti}",
             data: { role: "edit_api_key", parent: "#notes_#{key.id}" })
    end

    def render_edit_notes_form(key)
      render(Form.new(
               key,
               action: account_api_key_path(key.id),
               id: "edit_api_key_#{key.id}_form",
               cancel_target: "view_notes_#{key.id}_container",
               cancel_parent: "notes_#{key.id}"
             ))
    end

    def render_remove_button(key)
      Button(type: :delete,
             target: account_api_key_path(key.id),
             name: :remove.ti,
             variant: :outline,
             icon: :remove,
             id: "remove_api_key_#{key.id}")
    end

    def render_new_form_panel
      Accordion(id: "new_key_row", class: "mb-0") do |accordion|
        accordion.with_pane(id: "new_key_button_container",
                            expanded: true) { render_new_button }
        accordion.with_pane(id: "new_key_form_container") do
          render_new_form
        end
      end
    end

    # Rendered as a real `<a href=/new>` link so it gracefully
    # falls back to the standalone create page when JS is
    # disabled. With JS, Bootstrap collapse.js intercepts the
    # click via `data-toggle="collapse"` and prevents the
    # default navigation.
    def render_new_button
      # rubocop:disable MO/NoLinkStyledAsButton -- fallback_href needs
      # an <a>; Button::CollapseToggle has no such fallback.
      Link(type: :collapse_toggle,
           target_id: "new_key_form_container",
           fallback_href: new_account_api_key_path,
           closed_text: :account_api_keys_create_button.l,
           button: :default,
           id: "new_key_button",
           data: { parent: "#new_key_row" })
      # rubocop:enable MO/NoLinkStyledAsButton
    end

    def render_new_form
      render(Form.new(
               ::APIKey.new,
               action: account_api_keys_path,
               id: "new_api_key_form",
               cancel_target: "new_key_button_container",
               cancel_parent: "new_key_row"
             ))
    end
  end
end
