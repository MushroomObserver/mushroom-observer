# frozen_string_literal: true

# Copyright holder/date/license/notes/original_name fields for an
# Image -- shared by Components::Form::ImageAttachment::Fields
# (Project/Profile), Components::Form::UploadGallery::Fields
# (Observation/GlossaryTerm), and the standalone Image edit form
# (Views::Controllers::Observations::Images::Form). `field_for`
# abstracts over the two ways a caller builds a field: a standalone
# `FieldProxy` outside any form, or a Superform field bound to a
# model inside one -- both answer to FieldFactoryMethods's `.text`/
# `.date`/`.select`/`.textarea`.
class Components::Form::ImageFields < Components::Base
  prop :image, _Nilable(::Image)
  prop :user, ::User
  prop :field_for, Proc
  # GlossaryTerm's and Project/Profile's date is a copyright year, not
  # a capture date -- `year_only: true` hides the day/month selects
  # behind fixed hidden inputs (DateField's option), rather than
  # using a different field/param shape.
  prop :year_only, _Boolean, default: false
  prop :show_original_name, _Boolean, default: false
  prop :show_notes, _Boolean, default: true
  prop :notes_help, _Nilable(String), default: nil

  def view_template
    render_copyright_holder
    render_date
    render_license
    render_notes if @show_notes
    render_original_name if @show_original_name
  end

  private

  def render_copyright_holder
    render_inline_grow_text(
      :copyright_holder,
      value: @image&.copyright_holder || @user.legal_name,
      label: :form_images_copyright_holder
    )
  end

  def render_date
    field_component = @field_for.call(:when).date(
      value: @image&.when,
      wrapper_options: date_wrapper_options
    )
    unless @year_only
      field_component.with_help { trusted_html(:form_images_when_help.t) }
    end
    render(field_component)
  end

  def date_wrapper_options
    if @year_only
      { label: :when.ti, inline: true, year_only: true, wrap_class: "mb-3" }
    else
      { label: :form_images_when_taken, help_collapse: true }
    end
  end

  def render_license
    field_component = @field_for.call(:license_id).select(
      license_options,
      selected: selected_license_id,
      wrapper_options: { label: :license.ti, help_collapse: true,
                         help_well: true }
    )
    field_component.with_help { trusted_html(:form_images_license_help.t) }
    render(field_component)
  end

  def license_options
    License.available_names_and_ids(@image&.license || @user.license)
  end

  def selected_license_id
    (@image&.license || @user.license)&.id
  end

  def render_notes
    field_component = @field_for.call(:notes).textarea(
      value: @image&.notes,
      wrapper_options: notes_wrapper_options
    )
    field_component.with_help { trusted_html(@notes_help) } if @notes_help
    render(field_component)
  end

  def notes_wrapper_options
    opts = { label: :form_images_notes }
    opts[:help_collapse] = true if @notes_help
    opts
  end

  def render_original_name
    render_inline_grow_text(
      :original_name,
      value: @image&.original_name,
      label: :form_images_original_name
    )
  end

  # Label beside the field instead of above it, field stretched to
  # fill the row -- same shape as the year-only date field's `When:`.
  def render_inline_grow_text(key, value:, label:)
    render(@field_for.call(key).text(
             value: value,
             class: "flex-grow-1",
             wrapper_options: { label: label, inline: true, grow: true,
                                wrap_class: "mb-3" }
           ))
  end
end
