# frozen_string_literal: true

# For a model with one `belongs_to :image` (Project's banner, Profile's
# avatar) -- not the `has_many` path Observation/GlossaryTerm use
# (Components::Form::UploadGallery).
#
# Image slot (Image, below) -> [Reuse] or [Select] row -> hint ->
# copyright/license fields (Fields, below). Submits as part of the
# record's create/update request -- nothing here writes to the db.
# The caller renders a `record_param[image_id]` hidden field (it
# already has ApplicationForm's `hidden_field` sugar; this doesn't).
class Components::Form::ImageAttachment < Components::Base
  include Phlex::Slotable

  prop :image, _Nilable(::Image)
  prop :user, ::User
  prop :record_param, _Union(String, Symbol)
  prop :file_field_label, String
  prop :preview_class, String
  prop :crop_hint, _Nilable(String), default: nil
  prop :show_notes, _Boolean, default: true
  prop :centered, _Boolean, default: false

  slot :reuse_button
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

  def namespace
    "#{@record_param}[image]"
  end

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
      render_reuse_and_select_row
      DropPasteHint(wrap_class: "d-block mt-1", multiple: false)
      render(file_field_append_slot) if file_field_append_slot?
    end
  end

  def render_reuse_and_select_row
    div(class: class_names("d-flex flex-wrap align-items-center",
                           ("justify-content-center" if @centered))) do
      render_select_button
      if reuse_button_slot?
        whitespace
        span(class: "mx-2") { plain(:or.l) }
        whitespace
        render(reuse_button_slot)
      end
    end
  end

  # `field` is anything implementing FieldFactoryMethods -- here always
  # a standalone `FieldProxy`, since these fields nest under the
  # record's params (e.g. "project[image]"), not this component's.
  def render_select_button
    field = upload_field_proxy(:file)
    file_component = field.file(
      wrapper_options: { label: false, button_text: @file_field_label,
                         wrap_class: "mb-0 d-inline-block" },
      aria_label: @file_field_label,
      controller: "image-attachment",
      action: "change->image-attachment#select",
      data: { image_attachment_target: "upload" }
    )
    render(file_component)
  end

  def render_fields
    render(Components::Form::ImageAttachment::Fields.new(
             record_param: @record_param, image: @image, user: @user,
             show_notes: @show_notes
           ))
  end

  def upload_field_proxy(key)
    Components::ApplicationForm::FieldProxy.new(namespace, key, nil)
  end
end
