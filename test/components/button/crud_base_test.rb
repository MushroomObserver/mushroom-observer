# frozen_string_literal: true

require("test_helper")

class ButtonCRUDBaseTest < ComponentTestCase
  def test_basic_post_button
    html = render_crud_base(name: "Submit", target: "/some/path",
                            method: :post)

    assert_html(html, "form[action='/some/path']")
    assert_html(html, "button", text: "Submit")
    assert_no_html(html, "[data-turbo-confirm]")
  end

  def test_patch_button_with_confirm
    html = render_crud_base(name: "Remove", target: "/items/1/remove",
                            method: :patch, confirm: "Are you sure?")

    assert_html(html, "form[action='/items/1/remove']")
    assert_html(html, "input[name='_method'][value='patch']")
    assert_html(html, "form[data-turbo-confirm='Are you sure?']")
    assert_html(html, "button", text: "Remove")
  end

  def test_delete_button_with_destroy_action
    herbarium = herbaria(:nybg_herbarium)
    html = render_crud_base(name: "Destroy", target: herbarium,
                            method: :delete, action: :destroy,
                            confirm: "Are you sure?")

    # Should build path from model
    assert_html(html,
                "form[action='#{routes.herbarium_path(herbarium)}']")
    assert_html(html, "input[name='_method'][value='delete']")
    # Should build identifier class from action and model
    assert_html(html, ".destroy_herbarium_link_#{herbarium.id}")
    assert_html(html, "[data-turbo-confirm='Are you sure?']")
  end

  def test_button_with_icon
    html = render_crud_base(name: "Remove", target: "/items/1",
                            method: :patch, icon: :remove)

    # Icon should be rendered
    assert_html(html, "svg.mo-icon-remove")
    # Name should be in sr-only span for accessibility
    assert_html(html, ".sr-only", text: "Remove")
  end

  def test_raises_on_btn_class_in_class_kwarg
    assert_raises(ArgumentError) do
      render_crud_base(name: "Submit", target: "/path", method: :post,
                       class: "btn btn-primary")
    end
  end

  def test_button_with_model_target_builds_path_and_identifier
    herbarium = herbaria(:nybg_herbarium)
    html = render_crud_base(name: "Update", target: herbarium,
                            method: :patch)

    # Should build path: herbarium_path(herbarium.id) - method is separate
    assert_html(html,
                "form[action='#{routes.herbarium_path(herbarium)}']")
    # Should build identifier from method: patch_herbarium_link_123
    assert_html(html, ".patch_herbarium_link_#{herbarium.id}")
  end

  def test_button_with_confirm_shows_message_and_button_name
    html = render_crud_base(name: "Remove", target: "/items/1/remove",
                            method: :patch, confirm: "Remove this item?")

    # The dialog's body shows confirm; its heading stays "Are you sure?".
    assert_html(html, "[data-turbo-confirm='Remove this item?']")
    assert_no_html(html, "[data-turbo-confirm-title]")
    assert_html(html, "[data-turbo-confirm-button='Remove']")
  end

  private

  def render_crud_base(**)
    render(Components::Button::CRUDBase.new(**))
  end
end

# `Components::Button::CRUDBase` subclasses (`Delete`, `Edit`, `Download`,
# `Post`, `Put`, `Patch`) — verify each subclass's destroy / edit /
# fetch defaults stack correctly on top of the base `Button::CRUDBase`
# rendering.
class ButtonSubclassesTest < ComponentTestCase
  def test_delete_with_model_target
    herbarium = herbaria(:nybg_herbarium)
    html = render(Components::Button::Delete.new(target: herbarium))

    assert_html(html,
                "form[action='#{routes.herbarium_path(herbarium)}']")
    assert_html(html, "input[name='_method'][value='delete']")
    assert_html(html, ".destroy_herbarium_link_#{herbarium.id}")
    # .text-danger IS the Delete button's contract (CrudButton variant)
    # rubocop:disable-next MO/NoCosmeticClassAssertion
    assert_html(html, ".text-danger")
    assert_html(html, "[data-turbo-confirm]")
  end

  def test_delete_with_custom_name
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(Components::Button::Delete,
                         target: herbarium, name: "Delete it")

    assert_html(html, "button", text: "Delete it")
  end

  # Default icon. `Delete` auto-applies `icon: :delete`, which
  # renders the delete icon + sr-only label wrapper.
  def test_delete_default_icon
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(Components::Button::Delete, target: herbarium)

    assert_html(html, "button svg.mo-icon-delete")
    assert_html(html, "button .sr-only")
  end

  # Opt out of the default icon by passing `icon: nil`. Used by the
  # context-nav `[ DESTROY ]` text-link rendering path.
  def test_delete_icon_nil_opts_out
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(Components::Button::Delete,
                         target: herbarium, icon: nil)

    assert_no_html(html, "button svg.mo-icon")
    assert_no_html(html, "button .sr-only")
    assert_html(html, "input[name='_method'][value='delete']")
    # rubocop:disable-next MO/NoCosmeticClassAssertion
    assert_html(html, ".text-danger")
  end

  # Explicit icon override (e.g. `:remove`) wins over the default.
  def test_delete_icon_override
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(Components::Button::Delete,
                         target: herbarium, icon: :remove)

    assert_html(html, "button svg.mo-icon-remove")
  end

  # Default renders the standard btn-secondary frame.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_delete_default_btn_frame
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(Components::Button::Delete, target: herbarium)

    assert_html(html, "button.btn.btn-secondary")
    assert_html(html, "input[name='_method'][value='delete']")
    assert_html(html, ".text-danger")
  end

  # `variant: :outline` produces the outline button frame — the common
  # choice for CRUD index rows.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_delete_outline_variant
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(Components::Button::Delete,
                         target: herbarium, variant: :outline)

    assert_html(html, "button.btn.btn-outline-default")
  end

  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_delete_strip_variant
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(Components::Button::Delete,
                         target: herbarium, variant: :strip)

    assert_no_html(html, "button.btn-outline-default")
    assert_no_html(html, "button.btn")
    assert_html(html, "input[name='_method'][value='delete']")
    assert_html(html, ".text-danger")
    assert_html(html, "button svg.mo-icon-delete")
  end

  # A choice that turns something off keeps a black label.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_delete_without_danger
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(Components::Button::Delete,
                         target: herbarium, danger: false)

    assert_html(html, "input[name='_method'][value='delete']")
    assert_no_html(html, ".text-danger")
    assert_no_html(html, "[class*='false']")
  end

  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_delete_size_kwarg
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(
      Components::Button::Delete, target: herbarium, variant: :outline,
                                  size: :sm
    )

    assert_html(html, "button.btn.btn-outline-default.btn-sm")
  end

  # Delete with a String target: caller controls the path entirely,
  # no identifier class is built, but delete-action defaults
  # (text-danger, confirm, icon) still apply. `default_name` falls
  # back to `:destroy.ti` since there's no type to interpolate.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_delete_with_string_target
    html = render_button(Components::Button::Delete,
                         target: "/items/42", name: "Destroy")

    assert_html(html, "form[action='/items/42']")
    assert_html(html, "input[name='_method'][value='delete']")
    assert_html(html, ".text-danger")
    assert_no_html(html, ".destroy_link_")
    assert_html(html, "button svg.mo-icon-delete")
  end

  # Edit default: GET + `edit_<type>_path` + icon `:edit`.
  def test_edit_with_model_target
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(Components::Button::Edit, target: herbarium)

    assert_html(html,
                "a[href='#{routes.edit_herbarium_path(herbarium)}']")
    assert_no_html(html, "form")
    assert_html(html, ".edit_herbarium_link_#{herbarium.id}")
    assert_html(html, "a svg.mo-icon-edit")
    assert_html(html, "a .sr-only",
                text: :edit_object.t(type: :herbarium))
    assert_html(html, "a[data-tooltip-target='tip']")
  end

  # `icon: nil` opt-out for text-only edit links.
  def test_edit_icon_nil_opts_out
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(Components::Button::Edit,
                         target: herbarium, icon: nil)

    path = routes.edit_herbarium_path(herbarium)
    assert_html(html, "a[href='#{path}']",
                text: :edit_object.t(type: :herbarium))
    assert_no_html(html, "a svg.mo-icon")
    assert_no_html(html, "a .sr-only")
    assert_no_html(html, "a[data-tooltip-target='tip']")
  end

  # Default renders the standard btn-secondary frame.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_edit_default_btn_frame
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(Components::Button::Edit, target: herbarium)

    assert_html(html, "a.btn.btn-secondary")
  end

  # `variant: :outline` produces the outline button frame — the common
  # choice for CRUD index rows.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_edit_outline_variant
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(Components::Button::Edit,
                         target: herbarium, variant: :outline)

    assert_html(html, "a.btn.btn-outline-default")
  end

  # `variant: :strip` opt-out — icon-only inline edits in dense table rows.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_edit_strip_variant
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(Components::Button::Edit,
                         target: herbarium, variant: :strip)

    assert_no_html(html, "a.btn-outline-default")
    assert_no_html(html, "a.btn")
    assert_html(html, "a svg.mo-icon-edit")
  end

  # Edit with String target + explicit `class:` override.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_edit_with_string_target_and_class
    html = render_button(Components::Button::Edit,
                         target: "/items/42/edit", name: "Edit it",
                         variant: :link)

    assert_html(html, "a.btn.btn-link[href='/items/42/edit']")
    assert_html(html, "a svg.mo-icon-edit")
    assert_html(html, "a .sr-only", text: "Edit it")
  end

  # String / Hash targets have no recoverable type, so `default_name`
  # falls back to the generic `:edit.ti` instead of
  # `:edit_object.t(type: …)`.
  def test_edit_with_string_target_default_name
    html = render_button(Components::Button::Edit, target: "/items/42/edit")

    assert_html(html, "a .sr-only", text: :edit.ti)
  end

  # New: GET + explicit path + icon `:add`. Always pass an explicit
  # string path — new-form routes often require extra params
  # (e.g. `observation_id:`) that a model-instance target can't
  # express. The default name is the generic `:add.ti`; callers
  # should pass an explicit `name:`.
  def test_new_with_string_target_and_icon
    path = routes.new_herbarium_path
    html = render_button(Components::Button::New,
                         target: path, name: :new_object.t(type: :herbarium))

    assert_html(html, "a[href='#{path}']")
    assert_no_html(html, "form")
    assert_html(html, "a svg.mo-icon-add")
    assert_html(html, "a .sr-only",
                text: :new_object.t(type: :herbarium))
    assert_html(html, "a[data-tooltip-target='tip']")
  end

  # `icon: nil` opt-out: text-only new links.
  def test_new_icon_nil_opts_out
    path = routes.new_herbarium_path
    html = render_button(Components::Button::New,
                         target: path, name: "New Herbarium", icon: nil)

    assert_html(html, "a[href='#{path}']", text: "New Herbarium")
    assert_no_html(html, "a svg.mo-icon")
    assert_no_html(html, "a .sr-only")
    assert_no_html(html, "a[data-tooltip-target='tip']")
  end

  # Default renders the standard btn-secondary frame.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_new_default_btn_frame
    html = render_button(Components::Button::New,
                         target: routes.new_herbarium_path)

    assert_html(html, "a.btn.btn-secondary")
  end

  # `variant: :outline` produces the outline button frame.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_new_outline_variant
    html = render_button(Components::Button::New,
                         target: routes.new_herbarium_path,
                         variant: :outline)

    assert_html(html, "a.btn.btn-outline-default")
  end

  # Generic `:add.ti` fallback when no `name:` is supplied.
  def test_new_default_name_add_l
    html = render_button(Components::Button::New,
                         target: routes.new_herbarium_path)

    assert_html(html, "a .sr-only", text: :add.ti)
  end

  # Download: GET + explicit path + icon `:download`. The species
  # list controller's named route is `new_download_species_list_path`,
  # which doesn't match the standard `download_<resource>_path`
  # shape that `target: model` would auto-resolve to — callers
  # pass an explicit path String instead.
  def test_download_with_explicit_path
    species_list = species_lists(:first_species_list)
    path = routes.new_download_species_list_path(id: species_list.id)
    html = render_button(Components::Button::Download, target: path)

    assert_html(html, "a[href='#{path}']")
    assert_no_html(html, "form")
    assert_html(html, "a svg.mo-icon-download")
    assert_html(html, "a .sr-only")
  end

  # Post: form, no `_method` field (POST is default), no confirm,
  # button body is the name verbatim.
  def test_post
    html = render_button(Components::Button::Post,
                         name: "Create", target: "/items")

    assert_html(html, "form[action='/items']")
    assert_no_html(html, "input[name='_method']")
    assert_no_html(html, "[data-turbo-confirm]")
    assert_html(html, "button", text: "Create")
  end

  # Put + confirm: form action, `_method=put`, turbo-confirm message
  # and button data, body text.
  def test_put_with_confirm
    html = render_button(
      Components::Button::Put, name: "Replace", target: "/items/1",
                               confirm: "Sure?"
    )

    assert_html(html, "form[action='/items/1']")
    assert_html(html, "input[name='_method'][value='put']")
    assert_html(html, "[data-turbo-confirm='Sure?']")
    assert_html(html, "[data-turbo-confirm-button='Replace']")
    assert_html(html, "button", text: "Replace")
  end

  # Post defaults to `btn btn-secondary`.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_post_default_btn_frame
    html = render_button(Components::Button::Post,
                         name: "Submit", target: "/items")

    assert_html(html, "button.btn.btn-secondary")
  end

  # Explicit `variant:` overrides the default.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_post_variant_override
    html = render_button(
      Components::Button::Post, name: "Submit", target: "/items",
                                variant: :primary
    )

    assert_html(html, "button.btn.btn-primary")
    assert_no_html(html, "button.btn-secondary")
  end

  # `variant: :strip` suppresses the frame entirely (icon-only inline buttons).
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_post_variant_nil_suppresses_frame
    html = render_button(
      Components::Button::Post, name: "Submit", target: "/items",
                                variant: :strip
    )

    assert_no_html(html, "button.btn")
  end

  # Patch defaults to `btn btn-secondary`.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_patch_default_btn_frame
    html = render_button(Components::Button::Patch,
                         name: "Update", target: "/items/1")

    assert_html(html, "button.btn.btn-secondary")
  end

  # `variant: :strip` suppresses the frame (icon-only / inline patches).
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_patch_strip_suppresses_frame
    html = render_button(
      Components::Button::Patch, name: "Update", target: "/items/1",
                                 variant: :strip
    )

    assert_no_html(html, "button.btn")
  end

  # Put defaults to `btn btn-secondary`.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_put_default_btn_frame
    html = render_button(Components::Button::Put,
                         name: "Replace", target: "/items/1")

    assert_html(html, "button.btn.btn-secondary")
  end

  # `variant: :strip` suppresses the frame (icon-only / inline puts).
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_put_strip_suppresses_frame
    html = render_button(
      Components::Button::Put, name: "Replace", target: "/items/1",
                               variant: :strip
    )

    assert_no_html(html, "button.btn")
  end

  # Patch with `variant:` override: form, `_method=patch`, variant applied.
  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_patch_with_variant_override
    html = render_button(
      Components::Button::Patch, name: "Update", target: "/items/1",
                                 variant: :primary
    )

    assert_html(html, "form[action='/items/1']")
    assert_html(html, "input[name='_method'][value='patch']")
    assert_html(html, "button.btn.btn-primary", text: "Update")
    assert_no_html(html, "button.btn-secondary")
  end

  # --- Button::Get --------------------------------------------------

  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_get_button_renders_anchor_with_btn_default
    herbarium = herbaria(:nybg_herbarium)
    html = render_button(Components::Button::Get,
                         name: "View", target: herbarium)

    expected_href = routes.herbarium_path(herbarium)
    assert_html(html, "a.btn.btn-secondary[href='#{expected_href}']",
                text: "View")
    assert_no_html(html, "form")
  end

  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_get_button_with_string_target
    html = render_button(
      Components::Button::Get,
      name: "Merge",
      target: routes.herbaria_path(merge: 42),
      variant: :strip
    )

    assert_html(html, "a[href*='merge=42']", text: "Merge")
    assert_no_html(html, "a.btn-secondary")
  end

  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_get_button_accepts_size
    html = render_button(Components::Button::Get,
                         name: "Edit", target: "/foo", size: :sm)

    assert_html(html, "a.btn-sm[href='/foo']")
  end

  # --- Button::ModalToggle ------------------------------------------

  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_modal_toggle_renders_anchor_with_stimulus_data
    html = render_button(Components::Button::ModalToggle,
                         name: "Open Trust Settings",
                         target: "/trust/path", modal_id: "trust_settings")

    assert_html(html,
                "a[data-controller='modal-toggle']" \
                "[data-action='modal-toggle#showModal:prevent']" \
                "[data-modal='modal_trust_settings']" \
                "[href='/trust/path']")
    assert_html(html, "a.btn.btn-secondary", text: "Open Trust Settings")
  end

  # rubocop:disable-next MO/NoCosmeticClassAssertion
  def test_modal_toggle_plain_text_style
    html = render_button(
      Components::Button::ModalToggle,
      name: "Edit",
      target: "/edit/path",
      modal_id: "comment",
      variant: :strip
    )

    assert_html(html, "a[data-controller='modal-toggle'][href='/edit/path']")
    assert_no_html(html, "a.btn-secondary")
  end

  # --- Button::CollapseToggle -------------------------------------------

  def test_collapse_toggle_renders_button_with_state_spans
    html = render_button(Components::Button::CollapseToggle,
                         target_id: "map_div", open_text: "Hide Map",
                         closed_text: "Open Map", collapsed: true)

    assert_html(html, "button[type='button'][data-toggle='collapse']" \
                      "[data-target='#map_div']")
    assert_html(html, "button.collapsed")
    assert_html(html, "button .collapse-toggle-open", text: "Hide Map")
    assert_html(html,
                "button .collapse-toggle-closed", text: "Open Map")
  end

  def test_collapse_toggle_accepts_extra_class
    html = render_button(Components::Button::CollapseToggle,
                         target_id: "map_div", class: "map-toggle")

    assert_html(html, "button.map-toggle")
  end

  # `params:` threads hidden fields into the generated form so callers
  # can dispatch multiple actions to one endpoint without separate routes.
  def test_params_adds_hidden_fields_to_form
    html = render_button(
      Components::Button::Put,
      name: "Exclude",
      target: "/projects/1/violations/resolve",
      params: { project: { do: "exclude", obs_id: 42 } }
    )

    assert_html(html, "form input[name='project[do]'][value='exclude']")
    assert_html(html, "form input[name='project[obs_id]'][value='42']")
  end

  private

  def render_button(klass, **)
    render(klass.new(**))
  end
end
