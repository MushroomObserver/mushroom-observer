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

    # Images can only attach to a saved term -- New gets a note
    # instead.
    def render_image_management
      return p { :glossary_term_images_none.l } unless model.persisted?

      div(data: { controller: "image-attachment" }) do
        hr(class: "my-2")
        render_upload_controls
        hr(class: "my-2")
        render_gallery_heading
        render(Images::Gallery.new(term: model))
      end
    end

    def render_gallery_heading
      p { strong { append_colon(:glossary_term_images_heading.l) } }
    end

    def render_upload_controls
      Container(width: :text) do
        div(class: "mb-2") do
          render_reuse_images_button
          whitespace
          render_glossary_staged_upload_fields
        end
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

    def render_glossary_staged_upload_fields
      staged_upload_fields(
        target_type: "GlossaryTerm", target_id: model.id,
        file_field_label: :glossary_term_images_select.l,
        copyright_holder: @upload_copyright_holder,
        copyright_year: @upload_copyright_year,
        licenses: @licenses, upload_license_id: @upload_license_id,
        multiple: true, upload_button_label: :glossary_term_images_upload.l
      )
    end
  end
end
