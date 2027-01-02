# frozen_string_literal: true

# Form fields for editing image metadata in the observation and
# GlossaryTerm upload gallery. The field key is `image` for an
# upload image and `good_image` for an existing one. Uses FieldProxy
# to generate field names and IDs without a form object. Shared with
# Project's and Profile's single-image slot and the standalone Image
# edit form via Components::Form::ImageFields.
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
  prop :user, ::User
  prop :image, _Nilable(::Image), default: nil
  prop :img_id, Integer, &:to_i
  prop :upload, _Boolean, default: false
  prop :record_param, ::String, default: "observation"
  prop :year_only, _Boolean, default: false

  def view_template
    upload_messages if @upload
    render(Components::Form::ImageFields.new(
             image: @image, user: @user,
             field_for: ->(key) { image_field_proxy(key) },
             year_only: @year_only,
             show_original_name: !@upload
           ))
  end

  private

  # Replaced by js
  def upload_messages
    div(class: "carousel-upload-messages") do
      span(class: "text-danger warn-text") { "" }
      span(class: "text-success info-text") { "" }
    end
  end

  def image_field_proxy(field_key)
    type = @upload ? :image : :good_image
    ApplicationForm.image_field_proxy(type, @img_id, field_key, nil,
                                      record_param: @record_param)
  end
end
