# frozen_string_literal: true

module Views::Controllers::GlossaryTerms
  # Form for creating/editing glossary terms.
  class Form < ::Components::ApplicationForm
    prop :licenses, _Nilable(_Array(_Tuple(String, Integer))), default: nil
    prop :upload_copyright_holder, _Nilable(String), default: nil
    prop :upload_copyright_year, _Nilable(Integer), default: nil
    prop :upload_license_id, _Nilable(Integer), default: nil

    def view_template
      Container(width: :text) do
        render_locked_checkbox if in_admin_mode?
        render_name_field
        render_description_field
      end
      render_image_management
      submit(:save.ti, center: true)
    end

    private

    # Automatically determine action URL based on whether record is
    # persisted.
    def form_action
      return glossary_terms_path if model.nil? || !model.persisted?

      glossary_term_path(model)
    end

    def render_locked_checkbox
      checkbox_field(:locked, label: :edit_glossary_term_locked,
                              wrap_class: "form-group")
    end

    def render_name_field
      text_field(:name, label: :glossary_term_name,
                        data: { autofocus: true }) do |f|
        f.with_help do
          plain(:form_glossary_name_help.l)
          whitespace
          glossary_doc_link
        end
      end
    end

    def render_description_field
      textarea_field(:description,
                     label: :glossary_term_description,
                     rows: 16) do |f|
        f.with_help do
          plain(:form_glossary_description_help.l)
          whitespace
          glossary_doc_link
          plain(". ")
          trusted_html(:field_textile_link.t)
        end
      end
    end

    def glossary_doc_link
      Link(
        type: :get,
        name: :glossary_term_index_documentation.t,
        target: "https://github.com/MushroomObserver/mushroom-observer/" \
                "blob/main/doc/glossary.md"
      )
    end

    # Images can only attach to a saved term (see
    # GlossaryTerms::ImagesController) -- New gets a note instead.
    def render_image_management
      return p { :glossary_term_images_none.l } unless model.persisted?

      div(data: { controller: "glossary-term-images" }) do
        hr(class: "my-2")
        render_upload_controls
        hr(class: "my-2")
        render_gallery_heading
        render(Images::Gallery.new(term: model))
      end
    end

    def render_upload_controls
      Container(width: :text) do
        render_image_action_buttons
        render_upload_copyright_fields
      end
    end

    def render_gallery_heading
      p { strong { append_colon(:glossary_term_images_heading.l) } }
    end

    def render_image_action_buttons
      div(class: "mb-2") do
        render_reuse_images_button
        whitespace
        render_upload_images_button
      end
    end

    def render_reuse_images_button
      Button(
        type: :get,
        name: :image_reuse_images.l,
        target: ::Tab::GlossaryTerm::ReuseImages.new(term: model).path,
        icon: :reuse,
        icon_position: :after,
        show_label: :always
      )
    end

    def render_upload_images_button
      field = image_field_proxy(:upload)
      render_upload_image_field(
        field, :glossary_term_images_select.l,
        wrapper_options: { wrap_class: "mb-0 d-inline-block" },
        multiple: true,
        aria_label: :glossary_term_images_select.l,
        controller: "glossary-term-images",
        action: "change->glossary-term-images#select",
        data: { glossary_term_images_target: "upload" }
      )
    end

    # Copyright_holder/license/year for the next uploaded image --
    # pre-filled from the current user, editable, and read by the
    # Stimulus controller into the upload's manual fetch. None of this
    # is part of what the Name/Description form submits. Hidden until
    # a file is selected -- these fields have nothing to apply to
    # before that, so showing them unconditionally is confusing.
    def render_upload_copyright_fields
      div(class: "d-none mt-2",
          data: { glossary_term_images_target: "uploadFields" }) do
        div(data: { glossary_term_images_target: "preview" })
        div(class: "mb-2") { strong { plain(:image_copyright_holder.l) } }
        render_copyright_warning
        render_upload_holder_and_year_fields
        render_upload_license(
          image_field_proxy(:license_id), @licenses, @upload_license_id,
          data: { glossary_term_images_target: "license" }
        )
        render_confirm_upload_button
      end
    end

    def render_confirm_upload_button
      Button(
        name: :glossary_term_images_upload.l,
        class: "mt-2",
        data: {
          action: "glossary-term-images#confirmUpload",
          glossary_term_images_url_param: glossary_term_images_path(model.id)
        }
      )
    end

    def render_upload_holder_and_year_fields
      div(class: "form-row align-items-center") do
        div(class: "col-auto") do
          render_upload_copyright_holder(
            image_field_proxy(:copyright_holder), @upload_copyright_holder,
            data: { glossary_term_images_target: "copyrightHolder" }
          )
        end
        div(class: "col-auto") do
          render_upload_year(
            image_field_proxy(:copyright_year), @upload_copyright_year,
            data: { glossary_term_images_target: "copyrightYear" }
          )
        end
      end
    end

    # Not part of this form's :glossary_term namespace -- the gallery's
    # Stimulus controller submits these itself, via a manual fetch to
    # GlossaryTerms::ImagesController#create.
    def image_field_proxy(key)
      value = case key
              when :upload then nil
              when :copyright_holder then @upload_copyright_holder
              when :copyright_year then @upload_copyright_year
              when :license_id then @upload_license_id
              end
      Components::ApplicationForm::FieldProxy.new("image", key, value)
    end
  end
end
