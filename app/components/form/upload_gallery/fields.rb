# frozen_string_literal: true

# Form fields for editing image metadata in the observation form.
#
# Fields include:
# - Notes (text area)
# - When taken (date select)
# - Copyright holder (text field)
# - License (select)
# - Original name (text field, existing images only)
#
# Handles both upload images (image) and existing images (good_image).
# Uses FieldProxy to generate field names/IDs without requiring a form object.
#
# @example
#   render Components::Form::UploadGallery::Fields.new(
#     user: @user,
#     image: @image,
#     img_id: 123,
#     upload: false
#   )
class Components::Form::UploadGallery::Fields < Components::Base
  # Properties
  prop :user, _Nilable(User)
  prop :image, _Nilable(::Image), default: nil
  prop :img_id, Integer, &:to_i
  prop :upload, _Boolean, default: false
  prop :record_param, ::String, default: "observation"

  def view_template
    upload_messages if @upload
    render_form_fields
  end

  private

  # Replaced by js
  def upload_messages
    div(class: "carousel-upload-messages") do
      span(class: "text-danger warn-text") { "" }
      span(class: "text-success info-text") { "" }
    end
  end

  def render_form_fields
    render_notes_field
    render_date_field
    render_copyright_field
    render_license_field
    render_original_name_field unless @upload
  end

  def render_notes_field
    field = image_field_proxy(:notes, @image&.notes)
    render(Components::ApplicationForm::TextareaField.new(
             field,
             rows: 2,
             wrapper_options: { label: :form_images_notes }
           ))
  end

  def render_date_field
    field = image_field_proxy(:when, @image&.when)
    render(Components::ApplicationForm::DateField.new(
             field,
             value: @image&.when,
             wrapper_options: { label: :form_images_when_taken }
           ))
  end

  def render_copyright_field
    field = image_field_proxy(:copyright_holder, @image&.copyright_holder)
    render(Components::ApplicationForm::TextField.new(
             field,
             wrapper_options: { label: :form_images_copyright_holder }
           ))
  end

  def render_license_field
    field = image_field_proxy(:license_id, selected_license)
    field_component = Components::ApplicationForm::SelectField.new(
      field,
      collection: license_options,
      wrapper_options: { label: :license.ti, help_collapse: true,
                         help_well: true }
    )
    field_component.with_help { trusted_html(:form_images_license_help.t) }
    render(field_component)
  end

  def render_original_name_field
    field = image_field_proxy(:original_name, @image&.original_name)
    render(Components::ApplicationForm::TextField.new(
             field,
             size: 40,
             wrapper_options: { label: :form_images_original_name }
           ))
  end

  def image_field_proxy(field_key, value)
    type = @upload ? :image : :good_image
    ApplicationForm.image_field_proxy(type, @img_id, field_key, value,
                                      record_param: @record_param)
  end

  def license_options
    if @upload || @image.nil?
      License.available_names_and_ids(@user&.license)
    else
      License.available_names_and_ids(@image&.license)
    end
  end

  def selected_license
    if @upload || @image.nil?
      @user&.license_id
    else
      @image&.license_id
    end
  end
end
