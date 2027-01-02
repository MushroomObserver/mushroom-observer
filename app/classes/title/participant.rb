# frozen_string_literal: true

class Title::Participant < Title
  def page_title(_user = nil)
    ERB::Util.html_escape(@object.name)
  end

  def document_title
    @object.name
  end
end
