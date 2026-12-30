# frozen_string_literal: true

module Views::Controllers::GlossaryTerms
  # Wrap of `GlossaryTerms::Form` for the create-new flow.
  class New < Views::FullPageBase
    prop :glossary_term, ::GlossaryTerm
    prop :user, ::User
    # Images already uploaded but not yet attached,
    # carried forward across a failed submission's reload -- see
    # GlossaryTermsController#update_good_images.
    prop :good_images, _Array(::Image), default: -> { [] }

    def view_template
      add_new_title(:create_object, :glossary_term)
      add_context_nav(::Tab::GlossaryTerm::FormNew.new)
      container_class(:full)

      render(Components::Form::ReusePanelHost.new) do
        render(Form.new(@glossary_term,
                        enctype: "multipart/form-data",
                        user: @user,
                        good_images: @good_images))
      end
    end
  end
end
