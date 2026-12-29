# frozen_string_literal: true

# "Drop or paste images anywhere, or [Select Photos]" hint beside an
# image-upload button. Every upload controller's drop zone spans the
# whole form or page. Hidden on touch devices (mo/_form_elements.scss)
# -- no drag source there.
#
# `multiple:` selects singular/plural wording: false for Project's
# and Profile's single-image flow, true (default) for Observation's
# and GlossaryTerm's multi-image carousel.
class Components::DropPasteHint < Components::Base
  prop :wrap_class, _Nilable(String), default: nil
  prop :multiple, _Boolean, default: true

  def view_template
    span(class: class_names("drop-paste-hint font-weight-bold",
                            @wrap_class)) do
      plain(hint_text)
    end
  end

  private

  def hint_text
    @multiple ? :drop_or_paste_images.l : :drop_or_paste_image.l
  end
end
