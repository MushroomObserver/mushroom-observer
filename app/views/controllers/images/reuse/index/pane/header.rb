# frozen_string_literal: true

# Stands in for `#header` while the Reuse pane is open (see
# content-pane_controller.js and `Views::Layouts::Header`), inserted
# before `#content` -- `Index::Pane` (the grid body) still inserts
# separately, before `#footer`. Mirrors the page header's shape: a
# title on the left, a back button flush right.
#
# The back button's label is a generic fallback here --
# content-pane_controller.js overwrites it with the originating page's
# title ("Back to Create Glossary Term") once it reads `#title`
# client-side, since this view has no access to that page's
# `content_for(:title)`.
module Views::Controllers::Images::Reuse
  class Index::Pane::Header < Views::Base
    prop :target, _Union(::Observation, ::GlossaryTerm, ::User, ::Project)

    def view_template
      div(id: "content_pane_header",
          class: "d-flex justify-content-between align-items-center " \
                 "px-card mb-2",
          data: header_data) do
        h1(id: "content_pane_title", class: "page-title") { plain(title) }
        Button(id: "content_pane_close", name: close_label,
               icon: :chevron_left, show_label: :always, variant: :outline,
               data: { action: "content-pane#close" })
      end
    end

    private

    def title
      return :image_reuse_modal_title_multi.l if multi_select?

      :image_reuse_modal_title.l
    end

    # Multi-select (Observation/GlossaryTerm) picks via a checkbox per
    # card, so closing the pane means "done picking", not "go back" --
    # the label stays put rather than being overwritten with "Back to
    # <page title>" (see content-pane_controller.js#setBackLabel).
    def close_label
      return :image_reuse_save_choices.t if multi_select?

      :image_reuse_back_to_form.t
    end

    # Present only for multi-select -- content-pane_controller.js
    # checks for its presence, not a value.
    def header_data
      multi_select? ? { keep_label: true } : {}
    end

    def multi_select?
      Index::Grid::MULTI_SELECT_TARGETS.any? { |klass| @target.is_a?(klass) }
    end
  end
end
