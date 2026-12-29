# frozen_string_literal: true

# "Remove" button for an image staged in a form -- a small red-text
# "Remove" with a trailing icon. The caller supplies `class:`/`data:`
# for the Stimulus wiring; this only fixes the shared visual shape
# and label.
class Components::Form::ImageRemoveButton < Components::Base
  prop :attributes, _Hash(Symbol, _Any?), :**

  def view_template
    Button(**button_opts)
  end

  private

  def button_opts
    mix({
          size: :sm, name: :image_remove_remove.l, icon: :remove,
          icon_class: "text-danger", icon_position: :after,
          show_label: :always
        }, @attributes)
  end
end
