# frozen_string_literal: true

# Copyright/license (+ optional notes/original_name) fields for a
# model with one `belongs_to :image`. Hidden only when there's no
# image -- shown for an existing/reused image on load, and
# image-attachment_controller.js toggles the wrapping `uploadFields`
# div as a file is staged or the slot is cleared. Delegates the
# fields themselves to Components::Form::ImageFields, shared with
# Observation/GlossaryTerm and the standalone Image edit form.
class Components::Form::ImageAttachment::Fields < Components::Base
  prop :record_param, _Union(String, Symbol)
  prop :image, _Nilable(::Image)
  prop :user, ::User
  prop :show_notes, _Boolean, default: true

  def view_template
    div(class: class_names("mt-3", ("d-none" if @image.nil?)),
        data: { image_attachment_target: "uploadFields",
                default_copyright_holder: @user.legal_name,
                default_license_id: @user.license&.id }) do
      div(class: "mb-3") do
        strong { plain(:image_copyright_holder.l) }
        render_copyright_warning
      end
      render(Components::Form::ImageFields.new(
               image: @image, user: @user,
               field_for: ->(key) { upload_field_proxy(key) },
               year_only: true,
               show_original_name: true,
               show_notes: @show_notes
             ))
    end
  end

  private

  def namespace
    "#{@record_param}[image]"
  end

  def render_copyright_warning
    Help(content: :image_copyright_warning.l, class: "d-block w-100 mt-1")
  end

  def upload_field_proxy(key)
    Components::ApplicationForm::FieldProxy.new(namespace, key, nil)
  end
end
