# frozen_string_literal: true

# Page-title-bar edit/delete icons. Renders edit + delete buttons
# gated by what the viewer can do to the object, via the same
# `Components::InlineIconBlock` spacing/styling every other inline
# edit/destroy icon pair in the app uses (see `Components::
# InlineCRUDLinks`) -- unlike that component's own `TARGET_HANDLERS`
# dispatch, this stays generic across every model via plain
# `AbstractModel#can_edit?`/`#destroyable?`, so it needs no per-model
# handler. The wrapping `div` always renders -- empty when the viewer
# has no permissions -- so the parent flex layout in `Views::Layouts::
# Header::PageTitle` is consistent regardless of permission state.
#
# Rendered into `content_for(:title_bar_actions)` by
# `Views::FullPageBase::Icons#add_edit_icons`.
#
# `Location` has a stricter destroy gate (model `destroyable?` + the
# viewer owns the record or is in admin mode), `Sequence` a wider one
# (`Sequence#can_destroy?`); `Observation` adds a
# read-only status icon beside edit/delete for a reflection; other
# models follow the edit-permission shape.
module Views::Layouts
  class Header::EditDeleteIcons < Views::Base
    prop :object, ::AbstractModel
    prop :user, _Nilable(::User), default: nil
    prop :show_delete, _Boolean, default: true

    def view_template
      div(class: "h5 my-1 d-flex align-items-center object_edit") do
        InlineIconBlock(items: [reflection_item, edit_item,
                                delete_item].compact,
                        margin_class: "ml-3")
      end
    end

    private

    def reflection?
      @object.is_a?(::Observation) && @object.reflection?
    end

    def reflection_item
      return nil unless reflection?

      # :reflection's cloud glyph, not :read_only's lock -- the lock
      # read as "can't be edited" to users; see #5655.
      ::Components::Icon.new(
        type: :reflection,
        title: :show_observation_reflection_read_only.l,
        wrap_class: ::Components::InlineIconBlock.item_class,
        center_tooltip: true
      )
    end

    # A read-only reflection keeps its edit icon: Edit opens a linked
    # companion observation for the changes, so its tooltip says that
    # instead of the generic "Edit Observation".
    def edit_item
      return nil unless can_edit_object?

      ::Components::Button::Edit.new(
        target: @object, variant: :strip,
        name: (:edit_reflection_tooltip.l if reflection?),
        class: ::Components::InlineIconBlock.item_class
      )
    end

    def delete_item
      return nil unless @show_delete && can_destroy_object?

      ::Components::Button::Delete.new(
        target: @object, variant: :strip,
        class: ::Components::InlineIconBlock.item_class
      )
    end

    def can_edit_object?
      in_admin_mode? || @object.can_edit?(@user)
    end

    def can_destroy_object?
      return can_destroy_location? if @object.is_a?(::Location)
      return can_destroy_sequence? if @object.is_a?(::Sequence)

      can_edit_object?
    end

    def can_destroy_location?
      return false unless @object.destroyable?

      in_admin_mode? || @object.user == @user
    end

    def can_destroy_sequence?
      in_admin_mode? || @object.can_destroy?(@user)
    end
  end
end
