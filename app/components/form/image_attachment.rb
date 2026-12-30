# frozen_string_literal: true

# For a model with one belongs_to :image. Project's banner and
# Profile's avatar are examples. Observation and GlossaryTerm use
# the has_many path instead, Components::Form::UploadGallery.
#
# Renders Image, the add-image row (Components::Form::ImageAddUI),
# a hint, then Fields' copyright/license fields. Submits with the
# record's create/update request. This component writes nothing to
# the db itself. The caller owns the record_param[image_id] hidden
# field.
class Components::Form::ImageAttachment < Components::Base
  include Phlex::Slotable

  prop :target, _Union(::Observation, ::GlossaryTerm, ::User, ::Project)
  prop :image, _Nilable(::Image)
  prop :user, ::User
  prop :record_param, _Union(String, Symbol)
  prop :preview_class, String
  prop :crop_hint, _Nilable(String), default: nil
  prop :show_notes, _Boolean, default: true
  prop :centered, _Boolean, default: false

  slot :reset_button
  slot :file_field_append

  def view_template
    div(class: ("text-center" if @centered)) do
      render_image
      render_add_controls
    end
    render_fields
  end

  private

  def render_image
    render(Components::Form::ImageAttachment::Image.new(
             image: @image, preview_class: @preview_class,
             crop_hint: @crop_hint
           )) do |img|
      img.with_reset_button { render(reset_button_slot) } if
        reset_button_slot?
    end
  end

  def render_add_controls
    div(class: class_names("image-add-controls", ("d-none" if @image)),
        data: { image_attachment_target: "addControls" }) do
      render(Components::Form::ImageAddUI.new(
               target: @target, upload_controller: "image-attachment",
               record_param: @record_param, centered: @centered
             ))
      DropPasteHint(wrap_class: "d-block mt-1", multiple: false)
      render(file_field_append_slot) if file_field_append_slot?
    end
  end

  def render_fields
    render(Components::Form::ImageAttachment::Fields.new(
             record_param: @record_param, image: @image, user: @user,
             show_notes: @show_notes
           ))
  end
end
