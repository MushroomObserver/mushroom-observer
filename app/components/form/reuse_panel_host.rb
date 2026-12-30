# frozen_string_literal: true

# Marks a page body (a form, plus any trailing content like a Danger
# Zone panel) as the reuse-panel controller's `form` target -- see
# form-images--reuse-panel_controller.js. The controller itself lives
# on the shared layout's `#content`
# (Views::Layouts::Application#render_header_and_main).
class Components::Form::ReusePanelHost < Components::Base
  def view_template(&block)
    div(data: { "form-images--reuse-panel-target": "form" }, &block)
  end
end
