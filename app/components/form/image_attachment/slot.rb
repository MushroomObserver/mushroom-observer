# frozen_string_literal: true

# Single-image slot for a belongs_to :image target (Project, User) --
# ImageAttachment plus the hidden <record>[image_id] field it submits
# with, under one fixed id. A reuse pick made from the Reuse panel
# (see form-images--reuse-panel_controller.js) replaces this whole id
# via turbo_stream, outside any form context, so both the preview and
# the hidden field update in one shot.
class Components::Form::ImageAttachment::Slot < Components::Base
  include Phlex::Slotable

  slot :reset_button
  slot :file_field_append

  prop :target, _Union(::User, ::Project)
  prop :user, ::User
  prop :record_param, _Union(String, Symbol)
  prop :preview_class, String
  prop :crop_hint, _Nilable(String), default: nil
  prop :centered, _Boolean, default: false

  def self.dom_id(target)
    "#{target.class.name.underscore}_image_slot"
  end

  def view_template
    div(id: self.class.dom_id(@target)) do
      render_attachment
      render_hidden_image_id
    end
  end

  private

  def render_attachment
    render(Components::Form::ImageAttachment.new(
             target: @target, image: @target.image, user: @user,
             record_param: @record_param, preview_class: @preview_class,
             crop_hint: @crop_hint, centered: @centered
           )) do |ui|
      ui.with_reset_button { render(reset_button_slot) } if
        reset_button_slot?
      ui.with_file_field_append { render(file_field_append_slot) } if
        file_field_append_slot?
    end
  end

  def render_hidden_image_id
    proxy = Components::ApplicationForm::FieldProxy.new(
      nil, "#{@record_param}[image_id]", @target.image_id
    )
    render(Components::ApplicationForm::HiddenField.new(
             proxy, data: { image_attachment_target: "imageId" }
           ))
  end
end
