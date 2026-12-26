# frozen_string_literal: true

module Views::Controllers::GlossaryTerms
  # Form for creating/editing glossary terms.
  class Form < ::Components::ApplicationForm
    prop :user, ::User
    # Images already uploaded but not yet attached --
    # either from an earlier failed submission's reload, or (on edit)
    # newly selected and pending the next Save. See
    # GlossaryTermsController#update_good_images.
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

    # Both flows (create and edit) share one pending-upload carousel --
    # selecting files only previews them; Save is what uploads and
    # attaches them (form-images--glossary-term, same job-style flow
    # as Observation's form). A carousel doesn't fit the text-width
    # container the Name/Description fields use above, so it -- and
    # the persisted-record gallery alongside it -- sit outside that
    # container instead.
    def render_image_management
      render_upload_carousel
      render_persisted_gallery if model.persisted?
    end

    def render_upload_carousel
      render_select_images_button
      render(Components::Form::UploadGallery.new(
               user: @user,
               images: @good_images,
               carousel_id: UPLOAD_CAROUSEL_ID,
               obs_thumb_id: model.thumb_image_id,
               record_param: "glossary_term",
               upload_controller: UPLOAD_CONTROLLER,
               exif_controller: nil
             ))
      render_good_image_ids_field
      render_thumb_image_id_field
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
               aria_label: :glossary_term_images_select.l,
               controller: UPLOAD_CONTROLLER,
               action: "change->#{UPLOAD_CONTROLLER}#addSelectedFiles",
               wrapper_options: { label: false,
                                  button_text: :glossary_term_images_select.l,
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

    # `data-controller="image-attachment"` here is for Gallery's
    # per-image remove buttons (image-attachment#remove) -- unrelated
    # to the upload carousel's form-images--glossary-term controller
    # above.
    def render_persisted_gallery
      div(data: { controller: "image-attachment" }) do
        hr(class: "my-2")
        render_reuse_images_button
        render_gallery_heading
        render(Images::Gallery.new(term: model))
      end
    end

    def render_gallery_heading
      p { strong { append_colon(:glossary_term_images_heading.l) } }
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
  end
end
