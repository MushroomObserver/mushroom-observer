# frozen_string_literal: true

module Views::Controllers::GlossaryTerms
  # Wrap of `GlossaryTerms::Form` for the edit flow.
  class Edit < Views::FullPageBase
    prop :glossary_term, ::GlossaryTerm
    prop :licenses, _Array(_Tuple(String, Integer))
    prop :upload_copyright_holder, String
    prop :upload_copyright_year, Integer
    prop :upload_license_id, _Nilable(Integer)

    def view_template
      add_edit_title(@glossary_term)
      add_context_nav(::Tab::GlossaryTerm::FormEdit.new(term: @glossary_term))
      container_class(:full)

      render(Form.new(@glossary_term,
                      licenses: @licenses,
                      upload_copyright_holder: @upload_copyright_holder,
                      upload_copyright_year: @upload_copyright_year,
                      upload_license_id: @upload_license_id))
    end
  end
end
