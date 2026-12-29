# frozen_string_literal: true

module Views::Controllers::GlossaryTerms
  # Form for creating/editing glossary terms.
  class Form < ::Components::ApplicationForm
    prop :user, ::User
    # The full set of images this carousel should end up attached --
    # the term's current images on edit, plus any newly selected ones
    # pending the next Save (or carried over from a failed
    # submission's reload). See GlossaryTermsController#update_good_images.
    prop :good_images, _Array(::Image), default: -> { [] }

    UPLOAD_CONTROLLER = "form-images--glossary-term"
    UPLOAD_CAROUSEL_ID = "glossary_term_upload_images_carousel"

    # `this.form.onsubmit` only means anything on a <form> element,
    # so the upload controller has to be declared on the form tag
    # itself, not a wrapping div.
    def around_template
      @attributes[:data] = upload_controller_data
      super
    end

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

    # One carousel for both already-attached and newly selected
    # images, same convergence as Observation's form: selecting files
    # only previews them, and removing any image (attached or pending)
    # only updates good_image_ids -- Save is what uploads, attaches,
    # and detaches, all at once (form-images--glossary-term, same
    # job-style flow Observation's form uses). A carousel doesn't fit
    # the text-width container the Name/Description fields use above,
    # so this section sits outside that container instead, same markup
    # as Observation's images panel.
    def render_image_management
      render(images_panel) do |panel|
        panel.with_heading { :images.ti }
        render_upload_body(panel)
        render_carousel_body(panel)
      end
    end

    def images_panel
      Components::Panel.new(
        id: "glossary_term_images",
        collapsible: true,
        collapse_target: ".glossary_term_images_inner",
        expanded: true
      )
    end

    def render_upload_body(panel)
      panel.with_body(collapse: true, id: "glossary_term_upload") do
        render_reuse_and_select_row
        DropPasteHint(wrap_class: "d-block mt-1")
        render_good_image_ids_field
        render_thumb_image_id_field
      end
    end

    def render_reuse_and_select_row
      div(class: "d-flex flex-wrap align-items-center") do
        render_select_images_button
        if model.persisted?
          whitespace
          span(class: "mx-2") { plain(:or.l) }
          whitespace
          render_reuse_images_button
        end
      end
    end

    def render_carousel_body(panel)
      panel.with_body(collapse: true, classes: "p-0 border-top",
                      id: "glossary_term_images_carousel") do
        render(Components::Form::UploadGallery.new(
                 user: @user,
                 images: @good_images,
                 carousel_id: UPLOAD_CAROUSEL_ID,
                 obs_thumb_id: model.thumb_image_id,
                 record_param: "glossary_term",
                 upload_controller: UPLOAD_CONTROLLER,
                 exif_controller: nil,
                 year_only: true
               ))
      end
    end

    def upload_controller_data
      {
        controller: UPLOAD_CONTROLLER,
        "#{UPLOAD_CONTROLLER}-target": "form",
        get_template_uri: images_item_template_path(
          target_type: "GlossaryTerm"
        ),
        record_param: "glossary_term",
        upload_max_size: MO.image_upload_max_size.to_s,
        localization: upload_localization.to_json
      }
    end

    def upload_localization
      max = (MO.image_upload_max_size.to_f / 1024 / 1024).round
      {
        uploading_text: :form_observations_uploading_images.t,
        image_too_big_text: :form_observations_image_too_big.t(max: max),
        creating_observation_text: :edit_translations_saving.t,
        months: :all_months.t,
        something_went_wrong: :form_glossary_term_upload_error.t
      }
    end

    def render_select_images_button
      field_proxy = Components::ApplicationForm::FieldProxy.new(
        "", :select_images_button, nil
      )
      render(Components::ApplicationForm::FileField.new(
               field_proxy,
               multiple: true,
               aria_label: :image_attachment_upload.l,
               controller: UPLOAD_CONTROLLER,
               action: "change->#{UPLOAD_CONTROLLER}#addSelectedFiles",
               wrapper_options: { label: false,
                                  button_text: :image_attachment_upload.l,
                                  wrap_class: "mb-0 d-inline-block" }
             ))
    end

    def render_good_image_ids_field
      input(type: "hidden", name: "glossary_term[good_image_ids]",
            value: @good_images.map(&:id).join(" "),
            data: { "#{UPLOAD_CONTROLLER}-target": "goodImageIds" })
    end

    # Static hidden sidecar, same convention as Observation's -- see
    # Views::Controllers::Observations::Form::Upload#render_thumb_image_id_field.
    def render_thumb_image_id_field
      input(type: "hidden", name: "glossary_term[thumb_image_id]",
            value: "", autocomplete: "off")
    end

    def render_reuse_images_button
      Button(
        type: :get,
        name: :image_attachment_reuse.l,
        target: ::Tab::GlossaryTerm::ReuseImages.new(term: model).path,
        icon: :reuse,
        icon_position: :after,
        show_label: :always
      )
    end
  end
end
