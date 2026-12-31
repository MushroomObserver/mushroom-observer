# frozen_string_literal: true

require("test_helper")

module Views::Controllers::Names
  class FormTest < ComponentTestCase
    def setup
      super
      @user = users(:rolf)
    end

    def test_new_form
      html = render_form(model: Name.new(rank: "Species"), name_string: "")

      # Form structure
      assert_html(html, "form#name_form")
      assert_html(html, "form[action='/names'][method='post']")
      assert_html(html, "button[type='submit']", text: :create.ti)

      # Help and fields
      assert_html(html, "input[name='name[icn_id]']")
      assert_includes(html, :form_names_icn_id.l)

      # Rank select
      assert_html(html, "select[name='name[rank]']")
      assert_includes(html, :rank.ti)
      assert_html(html, "option[value='Species']")
      assert_html(html, "option[value='Genus']")
      assert_html(html, "option[value='Family']")

      # Rank select order: Domain (highest) down to Form (lowest) -
      # customary rank ordering, reverse of Name.all_ranks/the enum
      # definition order.
      doc = Nokogiri::HTML5.fragment(html)
      rank_values = doc.css("select[name='name[rank]'] option").pluck("value")
      assert_equal(["", *Name.all_ranks.reverse], rank_values,
                   "Wrong rank choices")

      # Status select
      assert_html(html, "select[name='name[deprecated]']")
      assert_includes(html, :status.ti)
      assert_includes(html, :accepted.ti)
      assert_includes(html, :deprecated.ti)

      # Text name and author fields -- help text is collapsed behind
      # a help-trigger icon, not always visible.
      assert_html(html, "textarea[name='name[text_name]'][data-autofocus]")
      assert_includes(html, :form_names_text_name.l)
      assert_includes(html, :form_names_text_name_help.l)
      assert_html(html, "a.info-collapse-trigger[href='#name_text_name_help']")
      assert_html(html, "textarea[name='name[author]']")
      assert_includes(html, :authority.ti)
      assert_includes(html, :form_names_author_help.l)
      assert_html(html, "a.info-collapse-trigger[href='#name_author_help']")

      # Citation field -- same collapsed-help treatment.
      assert_html(html, "textarea[name='name[citation]']")
      assert_includes(html, :citation.ti)
      assert_includes(html, :form_names_citation_help.l)
      assert_html(html, "a.info-collapse-trigger[href='#name_citation_help']")

      # Notes field with between content
      assert_html(html, "textarea[name='name[notes]']")
      assert_includes(html, :form_names_taxonomic_notes.l)
      assert_includes(html, :shared_textile_help.l)
      assert_html(html, ".mark")

      # No misspelling fields for new form without misspelling param
      assert_not_includes(html, "name[misspelling]")
      assert_not_includes(html, "name[correct_spelling]")
    end

    def test_new_form_starts_with_name_and_hides_the_rest
      html = render_form(model: Name.new, name_string: "")

      assert_equal("name[text_name]", visible_field_names(html).first,
                   "Name should be the first field")
      %w[rank deprecated author icn_id citation notes].each do |field|
        assert_html(html, "#name_details_inner [name='name[#{field}]']")
      end
      assert_no_html(html, "#name_details_inner [name='name[text_name]']")
      assert_html(html, "p", text: :form_names_name_only_help.l)
      assert_no_html(html, "#name_details_inner p",
                     text: :form_names_name_only_help.l)
      assert_no_html(html, "#name_details_inner button[type='submit']")
      assert_no_html(html, "#name_details_inner.#{expanded_class}")
      assert_html(html, "option[value=''][selected]",
                  text: :form_names_rank_from_name.l)
    end

    def test_new_form_with_details_expanded
      html = render_form(model: Name.new, name_string: "",
                         details_expanded: true)

      assert_html(html, "#name_details_inner.#{expanded_class}")
    end

    def test_new_form_with_name_string
      name_string = "Agaricus campestris"
      html = render_form(model: Name.new(rank: "Species"),
                         name_string: name_string)

      assert_html(html, "textarea[name='name[text_name]']")
      assert_includes(html, name_string)
    end

    def test_edit_form
      name = names(:coprinus_comatus)
      html = render_form(model: name, name_string: name.text_name)

      assert_html(html, "button[type='submit']", text: :save_edits.ti)
      assert_html(html, "form[action='/names/#{name.id}'][method='post']")
      assert_html(html, "input[name='_method'][value='patch']")
      assert_equal("name[text_name]", visible_field_names(html).first,
                   "Name should be the first field")
      assert_no_html(html, "#name_details")
      assert_no_html(html, "p", text: :form_names_name_only_help.l)
      assert_no_html(html, "select[name='name[rank]'] option[value='']")
    end

    def test_edit_form_lookup_help
      help = :form_names_leave_blank_help.l
      name = names(:coprinus_comatus)
      name.assign_attributes(icn_id: 1, author: "Author", citation: "Citation")
      html = render_form(model: name, name_string: name.text_name)
      assert_no_html(html, "p", "Complete Name should not show lookup help",
                     text: help)

      name.citation = ""
      html = render_form(model: name, name_string: name.text_name)
      assert_html(html, "p", text: help)

      name.author = "sensu Author"
      html = render_form(model: name, name_string: name.text_name)
      assert_no_html(html, "p", "Name MO won't look up should not show help",
                     text: help)

      name.author = "Author"
      name.locked = true
      html = render_form(model: name, name_string: name.text_name)
      assert_no_html(html, "p", "Locked Name should not show lookup help",
                     text: help)
    end

    def test_locked_form
      locked_name = names(:lactarius_alpinus)
      locked_name.update!(locked: true)
      html = render_form(model: locked_name, name_string: locked_name.text_name)

      # Hidden fields instead of editable ones
      assert_html(html, "input[type='hidden'][name='name[rank]']")
      assert_html(html, "input[type='hidden'][name='name[deprecated]']")
      assert_html(html, "input[type='hidden'][name='name[text_name]']")
      assert_html(html, "input[type='hidden'][name='name[author]']")

      hidden_names = Nokogiri::HTML5.fragment(html).
                     css("input[type='hidden'][name^='name[']").pluck("name")
      assert_equal("name[text_name]", hidden_names.first,
                   "Name should be listed first")

      # Display text
      assert_includes(html, :show_name_locked.tp.as_displayed)
      rank_text = :"Rank_#{locked_name.rank.to_s.downcase}".l
      assert_includes(html, rank_text)
      status_text = locked_name.deprecated ? :deprecated.ti : :accepted.ti
      assert_includes(html, status_text)
    end

    def test_form_with_misspelling
      name = names(:coprinus_comatus)
      html = render_form(
        model: name,
        name_string: name.text_name,
        misspelling: true,
        correct_spelling: "Coprinus comatus"
      )

      assert_html(html, "input[name='name[misspelling]'][type='checkbox']")
      assert_includes(html, :form_names_misspelling.l)
      assert_html(html, "input[name='name[correct_spelling]']")
      assert_includes(html, :form_names_misspelling_it_should_be.l)
    end

    def test_locked_form_hides_misspelling_fields
      locked_name = names(:lactarius_alpinus)
      locked_name.update!(locked: true)
      html = render_form(
        model: locked_name,
        name_string: locked_name.text_name,
        misspelling: false
      )

      assert_not_includes(html, "name[misspelling]")
    end

    def test_form_with_approved_rank
      html = render_form(model: Name.new(rank: "Family"),
                         name_string: "Bolitinae",
                         approved_rank: "Family")

      assert_html(html, "input[type=hidden][name=approved_rank][value=Family]")
    end

    private

    def expanded_class
      ::Components::Collapsible::EXPANDED_CLASS
    end

    def visible_field_names(html)
      Nokogiri::HTML5.fragment(html).
        css("[name^='name[']:not([type='hidden'])").pluck("name")
    end

    def render_form(model:, name_string:, **)
      render(Form.new(model, user: @user, name_string: name_string,
                             completion_conflicts: [], **))
    end
  end
end
