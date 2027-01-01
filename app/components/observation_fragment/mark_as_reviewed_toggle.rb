# frozen_string_literal: true

# Component for rendering a toggle to mark observations as reviewed.
#
# https://stackoverflow.com/questions/68624668/how-can-i-submit-a-form-on-input-change-with-turbo-streams
#
# @example Default usage (lightbox caption)
#   obs_view = observation_view_for(@obs, @user)
#   ObservationFragment(type: :mark_as_reviewed_toggle,
#                        observation_view: obs_view)
#
# @example Grid box usage
#   ObservationFragment(type: :mark_as_reviewed_toggle,
#                        observation_view: obs_view,
#                        selector: "box_reviewed",
#                        label_class: "stretched-checkbox")
#
class Components::ObservationFragment::MarkAsReviewedToggle <
      Components::ApplicationForm
  prop :selector, String, default: "caption_reviewed"
  prop :label_class, String, default: ""

  def initialize(observation_view:, selector: "caption_reviewed",
                 label_class: "")
    super(observation_view,
          selector: selector,
          label_class: label_class,
          id: "#{selector}_form_#{observation_view.observation_id}",
          method: :put,
          data: { reviewed_toggle_target: "form" })
  end

  def view_template
    checkbox_field(:reviewed,
                   label: reviewed_text,
                   label_class: label_class_value,
                   wrap_class: "d-inline",
                   label_row_class: "justify-content-center",
                   id: checkbox_id,
                   label_for: nil,
                   data: checkbox_data)
  end

  def around_template
    div(class: "d-inline", data: outer_data,
        id: "#{@selector}_toggle_#{model.observation_id}") do
      super
    end
  end

  protected

  def form_action
    observation_view_path(id: model.observation_id)
  end

  private

  def reviewed_text
    model.reviewed ? :marked_as_reviewed.l : :mark_as_reviewed.l
  end

  # The "_lb" suffix keeps this id distinct from lightGallery's clone
  # of it in `.lg-sub-html` -- lightgallery_controller.js strips the
  # suffix off the clone, so each copy's id stays unique.
  def checkbox_id
    "#{@selector}_#{model.observation_id}_lb"
  end

  def label_class_value
    class_names("caption-reviewed-link", @label_class)
  end

  def stretched?
    @label_class.split.include?("stretched-checkbox")
  end

  def outer_data
    data = { controller: "reviewed-toggle" }
    if stretched?
      data[:controller] += " checkbox-zone"
      data[:action] = "click->checkbox-zone#toggle"
    end
    data
  end

  def checkbox_data
    data = { action: "reviewed-toggle#submitForm" }
    data[:checkbox_zone_target] = "checkbox" if stretched?
    data
  end
end
