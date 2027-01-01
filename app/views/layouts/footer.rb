# frozen_string_literal: true

module Views::Layouts
  # The page's `<footer>` -- a sibling of `#content` (`<main>`), not
  # nested inside it, sharing the same `content_for(:container_class)`
  # width so its border lines up with the header's. Renders nothing
  # when there's no translator's-credit content to show.
  class Footer < Views::Base
    def view_template
      lang = Language.for_locale(I18n.locale)
      return unless lang && (!lang.official || Language.tracking_usage?)

      footer(id: "site_footer",
             class: class_names(content_for(:container_class),
                                "border-top p-card hidden-print")) do
        render(TranslatorsCredit.new)
      end
    end
  end
end
