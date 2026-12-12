# frozen_string_literal: true

module Views::Controllers::GlossaryTerms
  # Form for creating/editing glossary terms.
  class Form < ::Components::ApplicationForm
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
          whitespace
          plain(:form_glossary_description_image_macro_note.l)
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
        render_image_action_buttons
        hr(class: "my-2")
        strong { append_colon(:glossary_term_images_heading.l) }
        render(Images::Gallery.new(term: model))
      end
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
      field_proxy = Components::ApplicationForm::FieldProxy.new(
        "", :upload_glossary_images, nil
      )
      render(Components::ApplicationForm::FileField.new(
               field_proxy,
               multiple: true,
               aria_label: :glossary_term_images_upload.l,
               controller: "glossary-term-images",
               action: "change->glossary-term-images#upload",
               data: {
                 glossary_term_images_url_param:
                   glossary_term_images_path(model.id)
               },
               wrapper_options: {
                 label: false, button_text: :glossary_term_images_upload.l,
                 wrap_class: "mb-0 d-inline-block"
               }
             ))
    end
  end
end
