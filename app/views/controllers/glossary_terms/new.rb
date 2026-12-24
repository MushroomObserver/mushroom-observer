# frozen_string_literal: true

module Views::Controllers::GlossaryTerms
  # Wrap of `GlossaryTerms::Form` for the create-new flow.
  class New < Views::FullPageBase
    prop :glossary_term, ::GlossaryTerm

    def view_template
      add_new_title(:create_object, :glossary_term)
      add_context_nav(::Tab::GlossaryTerm::FormNew.new)

      render(Form.new(@glossary_term))
    end
  end
end
