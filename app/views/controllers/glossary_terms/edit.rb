# frozen_string_literal: true

module Views::Controllers::GlossaryTerms
  # Wrap of `GlossaryTerms::Form` for the edit flow.
  class Edit < Views::FullPageBase
    prop :glossary_term, ::GlossaryTerm
    prop :user, ::User
    # Images already uploaded but not yet attached,
    # carried forward across a failed submission's reload -- see
    # GlossaryTermsController#update_good_images.
    prop :good_images, _Array(::Image), default: -> { [] }

    def view_template
      add_edit_title(@glossary_term)
      add_context_nav(::Tab::GlossaryTerm::FormEdit.new(term: @glossary_term))
      container_class(:full)

      render(Components::Form::ReusePanelHost.new) do
        render(Form.new(@glossary_term, user: @user,
                                        good_images: @good_images))
      end
    end
  end
end
