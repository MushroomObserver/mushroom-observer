# frozen_string_literal: true

module Views::Controllers::Account::Profile
  # The profile edit page's one form: name/location/notes/mailing
  # address in the left column, the image slot (select/preview/
  # remove, reuse-an-existing-image) in the right. One `<form>`, one
  # Save -- both columns submit together.
  class Form < ::Components::ApplicationForm
    ID = "account_profile_form"

    prop :show_reset_link, _Boolean, default: false

    def initialize(model, **)
      super(model, id: ID, **)
    end

    def around_template
      @attributes[:enctype] = "multipart/form-data"
      @attributes[:data] = { controller: "image-attachment" }
      super
    end

    def form_action
      account_profile_path
    end

    def view_template
      super do
        Row do
          Column(xs: 12, sm: 6) { render_text_fields }
          Column(xs: 12, sm: 6) { render_image_section }
        end
        submit(:update.ti, center: true)
      end
    end

    private

    def render_text_fields
      render_name_field
      render_place_name_field
      render_notes_field
      render_mailing_address_field
    end

    def render_name_field
      text_field(:name, label: :name.ti)
    end

    def render_place_name_field
      autocompleter_field(:place_name, type: :location,
                                       label: :profile_location,
                                       label_appends: "(33%)",
                                       hidden_name: :location_id,
                                       hidden_value: model.location_id)
    end

    def render_notes_field
      textarea_field(:notes, label: :profile_notes,
                             rows: 10, label_appends: "(33%)")
    end

    def render_mailing_address_field
      textarea_field(:mailing_address,
                     label: :profile_mailing_address, rows: 5)
    end

    def render_image_section
      Panel() do |panel|
        panel.with_heading { :image.ti }
        panel.with_body(classes: "d-flex flex-column align-items-center") do
          render_image_fields
        end
      end
    end

    def render_image_fields
      render(Components::Form::ImageAttachment.new(
               image: model.image, user: model, record_param: :user,
               file_field_label: :image_attachment_upload.l,
               preview_class: "profile-image-wrap d-block",
               centered: true
             )) do |ui|
        ui.with_reuse_button { render_reuse_image_button }
        ui.with_reset_button { render_reset_staged_image_link } if
          @show_reset_link
        ui.with_file_field_append { render_file_field_append }
      end
      hidden_field("user[image_id]", value: model.image_id,
                                     data: { image_attachment_target:
                                             "imageId" })
    end

    # Undoes a reuse pick that hasn't been saved -- drops back to this
    # page with no image_id, so the slot shows the user's current
    # image again instead of the picked one staying stuck until Save.
    def render_reset_staged_image_link
      Button(type: :get, name: :image_reset_pick.l,
             target: edit_account_profile_path, size: :sm,
             show_label: :always)
    end

    def render_file_field_append
      Help(element: :span, content: "(33%)", class: "ml-2")
    end

    def render_reuse_image_button
      tab = ::Tab::Account::ReuseProfileImage.new(user: model)
      Button(type: :get, name: tab.title, target: tab.path,
             icon: tab.html_options[:icon], show_label: :always)
    end
  end
end
